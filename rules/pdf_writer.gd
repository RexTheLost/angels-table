class_name PdfWriter
extends RefCounted
## A tiny PDF writer: each page is one full-page JPEG picture (the sheet is drawn by the game with
## its own fonts and textures, then saved here). Opens and prints in any PDF reader.

var pages: Array = []      # [{jpg: PackedByteArray, w: px, h: px, pw: points, ph: points}]

const LETTER := Vector2(612, 792)    # points (1/72 inch)
const A4 := Vector2(595.28, 841.89)


## Add a page from an image, stretched over a page of `page_pt` points.
func add_image_page(img: Image, page_pt: Vector2, quality := 0.9) -> void:
	if img.get_format() != Image.FORMAT_RGB8:
		img = img.duplicate()
		img.convert(Image.FORMAT_RGB8)
	pages.append({"jpg": img.save_jpg_to_buffer(quality), "w": img.get_width(), "h": img.get_height(),
		"pw": page_pt.x, "ph": page_pt.y})


func to_bytes() -> PackedByteArray:
	var out := PackedByteArray()
	var offsets := []          # byte offset of each object (1-based ids)
	var add := func(s: String) -> void:
		out.append_array(s.to_utf8_buffer())
	add.call("%PDF-1.4\n%âãÏÓ\n")
	var n := pages.size()
	# ids: 1 catalog, 2 page tree, then per page i: page 3+3i, content 4+3i, image 5+3i
	var kids := []
	for i in n:
		kids.append("%d 0 R" % (3 + 3 * i))
	var objs := []
	objs.append("<< /Type /Catalog /Pages 2 0 R >>")
	objs.append("<< /Type /Pages /Kids [%s] /Count %d >>" % [" ".join(kids), n])
	for i in n:
		var p: Dictionary = pages[i]
		var pw := "%.2f" % float(p.pw)
		var ph := "%.2f" % float(p.ph)
		objs.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %s %s] /Resources << /XObject << /Im0 %d 0 R >> >> /Contents %d 0 R >>" % [pw, ph, 5 + 3 * i, 4 + 3 * i])
		var cs := "q %s 0 0 %s 0 0 cm /Im0 Do Q\n" % [pw, ph]
		objs.append({"dict": "<< /Length %d >>" % cs.length(), "data": cs.to_utf8_buffer()})
		objs.append({"dict": "<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length %d >>" % [int(p.w), int(p.h), (p.jpg as PackedByteArray).size()], "data": p.jpg})
	for i in objs.size():
		offsets.append(out.size())
		add.call("%d 0 obj\n" % (i + 1))
		var o = objs[i]
		if o is String:
			add.call(o + "\n")
		else:
			add.call(str(o.dict) + "\nstream\n")
			out.append_array(o.data)
			add.call("\nendstream\n")
		add.call("endobj\n")
	var xref := out.size()
	add.call("xref\n0 %d\n0000000000 65535 f \n" % (objs.size() + 1))
	for off in offsets:
		add.call("%010d 00000 n \n" % int(off))
	add.call("trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % [objs.size() + 1, xref])
	return out


func save(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(to_bytes())
	f.close()
	return OK
