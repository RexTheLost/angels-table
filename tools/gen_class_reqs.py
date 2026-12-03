"""Builds data/class_requirements.json: every class's written requirement as a structured rule
for CharacterBuilder.class_requirement_status(). Common shapes are parsed; the rest are written
by hand below (HAND), each checked against the official text."""
import json, re

import os
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '')
classes = json.load(open(ROOT + 'data/rules/0.13.3/classes.json', encoding='utf8'))
name_to_id = {c['name'].lower().strip(): c['classId'] for c in classes}
name_to_id.update({'iaido style': 'iai-style', 'onmyoji': 'onmyoji-', 'magitechnician': 'magitechnician-',
                   'flash star blade style': 'flash-star-blade-style-', 'animal summoner': 'animal-summoner'})


def req_text(c):
    return (c.get('requirements_text') or re.sub('<[^>]+>', ' ', c.get('requirements') or '')).replace('\ufffd', "'").strip()


def ids_of(names):
    out = []
    for n in names:
        n = n.strip().lower().strip('.')
        if n in name_to_id:
            out.append(name_to_id[n])
        else:
            return None
    return out


def split_names(s):
    s = s.replace(' or ', ', ').replace(' and ', ', ')
    return [x for x in (p.strip() for p in s.split(',')) if x]


EL = r'(fire|wind|earth|water|frost|lightning|dark|holy)'


def parse(t):
    low = t.lower().strip().rstrip('.')
    if low in ('', 'none', '-'):
        return {}
    if low in ('any class mastered', 'at least 1 class mastered'):
        return {"mastered_any": 0}
    m = re.fullmatch(r'any class mastered or (?:have )?' + EL + r' (?:element )?master(?:y|ed)', low)
    if m:
        return {"any": [{"mastered_any": 0}, {"element": m.group(1)}]}
    m = re.fullmatch(r'(.+?) mastered or ' + EL + r' master(?:y|ed)', low)
    if m and ids_of(split_names(m.group(1))):
        return {"any": [{"mastered": ids_of(split_names(m.group(1)))}, {"element": m.group(2)}]}
    m = re.fullmatch(r'(.+?) mastered', low)
    if m and ids_of(split_names(m.group(1))):
        return {"mastered": ids_of(split_names(m.group(1)))}
    return None


HAND = {
    "abjurer": {"all": [{"ability": "Arcane Barrier"}, {"damage_spell": True}]},
    "acolyte": {"any": [{"bt": ["divine-s-chosen"]}, {"race": ["human"]}]},
    "aeromancer": {"any": [{"mastered_any": 0}, {"element": "wind"}]},
    "aetherologist": {"all": [{"mastered": ["sorcerer", "mage"]}, {"mastered_any": 2}]},
    "angelblooded": {"bt": ["angelblooded--human---restricted-"]},
    "assassin": {"all": [{"mastered": ["rogue", "culinarian"]}, {"mastered_any": 2}]},
    "aurora-blade-style": {"all": [{"mastered_any": 0}, {"prof_any": ["Light Swords", "Longsword", "Katana", "Dueling Weapons"]}]},
    "biochemist": {"mastered": ["alchemist", "transmuter"]},
    "bard": {"any": [{"mastered": ["idol"]}, {"expertise": "Art", "names": ["Singing", "Idol"], "min": 5},
                      {"gm": "at least 5 points in an Art expertise of an instrument"}]},
    "battle-mage": {"all": [{"spell": True}, {"prof_kind": "melee"}]},
    "chronofighter": {"all": [{"mastered_any": 0}, {"prof_kind": "melee"}]},
    "colossus": {"all": [{"mastered_any": 2}, {"mastered": ["adventurer", "fighter"]}]},
    "cryomancer": {"any": [{"mastered_any": 0}, {"element": "frost"}]},
    "death-knight": {"all": [{"mastered": ["armorsmith", "fighter"]}, {"mastered_any": 2}]},
    "dragoon": {"all": [{"mastered": ["lancer"]}, {"any": [{"expertise": "Athletics", "names": ["Jumping"], "min": 10}, {"subrace": ["jiangshi"]}]}]},
    "earthcleaving-style": {"all": [{"mastered_any": 0}, {"prof_kind": "two-handed melee"}]},
    "electromancer": {"any": [{"mastered_any": 0}, {"element": "lightning"}]},
    "eremancer": {"any": [{"mastered_any": 0}, {"element": "dark"}]},
    "evil-eye": {"all": [{"mastered_any": 0}, {"eye_slot": True}]},
    "executor": {"all": [{"mastered_any": 0}, {"steps_in": "acolyte"}]},
    "fae-knight": {"all": [{"race": ["fae"]}, {"mastered_any": 0}]},
    "faerie-light-eyes": {"all": [{"bt": ["mystic-eyes-of-faerie-light--fae-"]}, {"eye_slot": True}]},
    "flame-sentinel": {"any": [{"mastered": ["mage"]}, {"element": "fire"}]},
    "flash-star-blade-style-": {"all": [{"mastered_any": 0}, {"prof_any": ["Light Swords", "Longsword", "Katana", "Dueling Weapons"]}]},
    "geomancer": {"any": [{"mastered_any": 0}, {"element": "earth"}]},
    "granite-warden": {"any": [{"mastered": ["mage"]}, {"element": "earth"}]},
    "gravitect": {"all": [{"mastered": ["mage"]}, {"mastered_any": 2}]},
    "graviturge": {"all": [{"mastered": ["mage", "sorcerer"]}, {"mastered_any": 2}]},
    "gun-paladin": {"all": [{"race": ["human"]}, {"mastered": ["ranger"]}]},
    "gunfu": {"all": [{"mastered": ["cultivator", "martial-artist"]}, {"mastered": ["gunslinger"]}]},
    "hydromancer": {"any": [{"mastered_any": 0}, {"element": "water"}]},
    "iai-style": {"all": [{"mastered_any": 0}, {"prof_any": ["Katana"]}]},
    "lancer": {"all": [{"mastered": ["cavalier", "adventurer", "fighter"]}, {"prof_any": ["Polearms", "Lance"]}]},
    "mist-veil-elegy": {"any": [{"mastered": ["idol", "bard"]}, {"all": [{"expertise": "Art", "names": ["Flute"], "min": 10}, {"mastered_any": 0}]}]},
    "mycomancer": {"any": [{"mastered": ["mage"]}, {"element": "earth"}]},
    "mystic-eyes-of-destruction": {"all": [{"any": [{"mastered": ["evil-eye"]}, {"all": [{"subrace": ["oni"]}, {"mastered_any": 2}]}]}, {"eye_slot": True}]},
    "mystic-eyes-of-domination": {"all": [{"any": [{"mastered": ["evil-eye"]}, {"all": [{"race": ["demon"]}, {"mastered_any": 2}]}]}, {"eye_slot": True}]},
    "mystic-eyes-of-petrification": {"all": [{"any": [{"mastered": ["evil-eye"]}, {"all": [{"subrace": ["lamiafolk"]}, {"mastered_any": 2}]}]}, {"eye_slot": True}]},
    "peltast": {"all": [{"mastered_any": 0}, {"prof_any": ["Thrown"]}]},
    "phantom-thief": {"all": [{"mastered": ["thief"]}, {"mastered": ["mage"]}]},
    "phosphomancer": {"any": [{"mastered_any": 0}, {"element": "holy"}]},
    "pyromancer": {"any": [{"mastered_any": 0}, {"element": "fire"}]},
    "seven-sorrows-sword-style": {"all": [{"mastered_any": 0}, {"prof_any": ["Katana", "Scythe", "Heavy Blades", "Small weapons"]}]},
    "shadow-thief": {"any": [{"mastered": ["rogue"]}, {"element": "dark"}]},
    "shield-paladin": {"all": [{"race": ["human"]}, {"prof_any": ["Shields"]}, {"prof_any": ["Medium Armor", "Heavy Armor"]}]},
    "shinigami-eyes": {"all": [{"mastered_any": 0}, {"bt": ["touched-by-death"]}, {"eye_slot": True}]},
    "spellblade": {"all": [{"spell": True}, {"element": "any"}, {"prof_kind": "any"}]},
    "swashbuckler": {"all": [{"mastered": ["fighter", "rogue", "ranger", "cultivator", "adventurer", "maid", "forager"]}, {"prof_any": ["Light Swords"]}]},
    "sword-paladin": {"race": ["human"]},
    "tactician": {"all": [{"mastered_any": 0}, {"skill": "History", "min": 5}]},
    "thief": {"any": [{"subrace": ["rabbitfolk"]}, {"all": [{"mastered": ["rogue"]}, {"ability": "Decipher Magic"}]}]},
    "transcendent-lightning-style": {"all": [{"mastered": ["cultivator", "martial-artist"]}, {"mastered_any": 2}]},
    "trickster": {"mastered_count": 2, "tier2_min": 1},
    "vampire": {"bt": ["curse-of-vampirism"]},
    "wave-palm-style": {"all": [{"mastered": ["cultivator", "martial-artist"]}, {"eye_slot": True}]},
    "windbringer": {"any": [{"mastered": ["mage"]}, {"element": "wind"}]},
    "zephyr-warder": {"any": [{"mastered": ["mage"]}, {"element": "wind"}]},
}

out = {"_legend": "Each class's written requirement (rules 0.13.3) as a rule for CharacterBuilder.class_requirement_status(). "
       "mastered: any of these classes at 8 steps; mastered_any: any other class mastered (N = that tier or higher, 0 = any tier); "
       "mastered_count / tier2_min; element: elemental mastery from owned ability text ('any' = one element); race / subrace ids; "
       "bt: one of these breakthroughs; prof_any: proficient in one of; prof_kind: melee / two-handed melee / any weapon; "
       "skill + min; expertise skill + names + min points; ability: owned ability name; spell / damage_spell; steps_in: any steps in "
       "that class; eye_slot: a free mystic eye slot; gm: the GM decides; all / any combine. Text: the official wording.",
       }
missing = []
for c in classes:
    cid = c['classId']
    t = req_text(c)
    rule = HAND.get(cid)
    if rule is None:
        rule = parse(t)
    if rule is None:
        missing.append((cid, t))
        rule = {"gm": t}
    out[cid] = {"text": t, "rule": rule}
json.dump(out, open(ROOT + 'data/class_requirements.json', 'w', encoding='utf8'), indent=1, ensure_ascii=False)
for m in missing:
    print('UNPARSED', m)
# verify the ids used exist
ids = {c['classId'] for c in classes}
def walk(r):
    if isinstance(r, dict):
        for k, v in r.items():
            if k == 'mastered':
                for x in v:
                    if x not in ids: print('BAD ID', x)
            elif k == 'steps_in' and v not in ids: print('BAD ID', v)
            else: walk(v)
    elif isinstance(r, list):
        for x in r: walk(x)
for k, v in out.items():
    if k != '_legend': walk(v['rule'])
print(len(out) - 1, 'classes')
