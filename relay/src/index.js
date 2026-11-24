// Angel's Table relay: invite codes for online play.
//
// Players can't reach each other's PCs without opening ports, so the GM's game (the host)
// asks this Worker for a short code and everyone connects OUT to the same room. The room
// (one Durable Object per code) passes messages between the host and each player and knows
// nothing about what is in them. It stores nothing but the host's key while the room is open.
//
//   POST /new                          -> {"code": "K7M2QX", "key": "<host key>"}
//   GET  /room/CODE?role=host&key=KEY  -> WebSocket; the host is always peer 1
//   GET  /room/CODE?role=join          -> WebSocket; a player gets the next free peer id
//
// Server -> client control frames (JSON text):
//   {"t":"welcome","id":N}  {"t":"join","id":N}  {"t":"leave","id":N}
//   {"t":"host_gone"}  {"t":"host_back"}  {"t":"closed"}  {"t":"error","m":"..."}
// Messages: a client sends {"to": N, "m": <anything>} (0 = everyone, N = that peer,
// -N = everyone but N); the room delivers {"from": <sender id>, "m": ...}. Players reach
// only the host; the host reaches anyone.
//
// If the host drops, players stay connected for HOST_GRACE_MS and are told "host_gone";
// the host can come back with the same code and key ("host_back"), then resends the table.

import { DurableObject } from "cloudflare:workers";

const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // no I, O, 0 or 1: easy to read out loud
const CODE_LENGTH = 6;
const MAX_PEOPLE = 8;              // the GM + 7 players
const MAX_MESSAGE = 2 << 20;       // 2 MiB: a table snapshot is far smaller
const HOST_GRACE_MS = 5 * 60 * 1000;

function randomText(n) {
	const bytes = crypto.getRandomValues(new Uint8Array(n));
	let out = "";
	for (const b of bytes) {
		out += ALPHABET[b % ALPHABET.length];
	}
	return out;
}

export default {
	async fetch(request, env) {
		const url = new URL(request.url);
		if (url.pathname === "/") {
			return new Response("Angel's Table relay: POST /new for an invite code.\n");
		}
		if (url.pathname === "/new" && request.method === "POST") {
			for (let attempt = 0; attempt < 6; attempt++) {
				const code = randomText(CODE_LENGTH);
				if (!(await env.ROOMS.getByName(code).isOpen())) {
					return Response.json({ code, key: randomText(16) });
				}
			}
			return new Response("No free room, try again.", { status: 503 });
		}
		const room = url.pathname.match(/^\/room\/([A-Z2-9]{6})$/);
		if (room) {
			if (request.headers.get("Upgrade") !== "websocket") {
				return new Response("Expected Upgrade: websocket", { status: 426 });
			}
			return env.ROOMS.getByName(room[1]).fetch(request);
		}
		return new Response("Not found", { status: 404 });
	},
};

export class Room extends DurableObject {
	// Whether this room is in use (so a new code is never one in use).
	async isOpen() {
		return this.ctx.getWebSockets().length > 0 || (await this.ctx.storage.get("key")) !== undefined;
	}

	async fetch(request) {
		const params = new URL(request.url).searchParams;
		const role = params.get("role") === "host" ? "host" : "join";
		const sockets = this.ctx.getWebSockets();
		const host = sockets.find((ws) => ws.deserializeAttachment()?.id === 1);
		const key = await this.ctx.storage.get("key");
		const [client, server] = Object.values(new WebSocketPair());
		this.ctx.acceptWebSocket(server);

		let refusal = "";
		if (role === "host" && host) {
			refusal = "That room already has a GM connected.";
		} else if (role === "host" && key !== undefined && params.get("key") !== key) {
			refusal = "That room belongs to another GM.";
		} else if (role === "join" && key === undefined) {
			refusal = "No table is open under that code.";
		} else if (role === "join" && sockets.length >= MAX_PEOPLE) {
			refusal = "That table is full.";
		}
		if (refusal !== "") {
			server.send(JSON.stringify({ t: "error", m: refusal }));
			server.close(4001, refusal);
			return new Response(null, { status: 101, webSocket: client });
		}

		let id = 1;
		if (role === "host") {
			if (key === undefined) {
				await this.ctx.storage.put("key", String(params.get("key") || randomText(16)));
			}
			await this.ctx.storage.deleteAlarm();
		} else {
			// Ids are never reused while the room is open.
			id = (await this.ctx.storage.get("next")) ?? 2;
			await this.ctx.storage.put("next", id + 1);
		}
		server.serializeAttachment({ id });
		server.send(JSON.stringify({ t: "welcome", id }));
		if (role === "join" && host) {
			host.send(JSON.stringify({ t: "join", id }));
		}
		if (role === "host") {
			// back after a drop: tell everyone, and tell the host who is still here
			for (const other of sockets) {
				const them = other.deserializeAttachment();
				if (them && them.id !== 1) {
					other.send(JSON.stringify({ t: "host_back" }));
					server.send(JSON.stringify({ t: "join", id: them.id }));
				}
			}
		}
		return new Response(null, { status: 101, webSocket: client });
	}

	async webSocketMessage(ws, message) {
		const me = ws.deserializeAttachment();
		if (!me || typeof message !== "string" || message.length > MAX_MESSAGE) {
			return;
		}
		let packet;
		try {
			packet = JSON.parse(message);
		} catch (e) {
			return;
		}
		const to = Number(packet.to) || 0;
		const out = JSON.stringify({ from: me.id, m: packet.m });
		for (const other of this.ctx.getWebSockets()) {
			const them = other.deserializeAttachment();
			if (!them || them.id === me.id) {
				continue;
			}
			if (me.id !== 1 && them.id !== 1) {
				continue; // players reach only the host
			}
			if (to === 0 || to === them.id || (to < 0 && them.id !== -to)) {
				other.send(out);
			}
		}
	}

	async webSocketClose(ws) {
		await this.left(ws);
	}

	async webSocketError(ws) {
		await this.left(ws);
	}

	async left(ws) {
		const me = ws.deserializeAttachment();
		try {
			ws.close(1000, "bye");
		} catch (e) {
			// already closed
		}
		const others = this.ctx.getWebSockets().filter((other) => other !== ws);
		if (me && me.id === 1) {
			// the GM dropped: players wait a while for them to come back
			for (const other of others) {
				try {
					other.send(JSON.stringify({ t: "host_gone" }));
				} catch (e) {
					// already closed
				}
			}
			await this.ctx.storage.setAlarm(Date.now() + HOST_GRACE_MS);
			return;
		}
		if (me) {
			const host = others.find((other) => other.deserializeAttachment()?.id === 1);
			if (host) {
				host.send(JSON.stringify({ t: "leave", id: me.id }));
			}
		}
		if (others.length === 0) {
			await this.ctx.storage.setAlarm(Date.now() + HOST_GRACE_MS);
		}
	}

	// The GM didn't come back (or everyone left): close the room for good.
	async alarm() {
		const host = this.ctx.getWebSockets().find((ws) => ws.deserializeAttachment()?.id === 1);
		if (host) {
			return;
		}
		for (const other of this.ctx.getWebSockets()) {
			try {
				other.send(JSON.stringify({ t: "closed" }));
				other.close(4000, "The GM left.");
			} catch (e) {
				// already closed
			}
		}
		await this.ctx.storage.deleteAll();
	}
}
