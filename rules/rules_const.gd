class_name RulesConst
extends RefCounted
## Fixed rules from the rulebook (0.13.3) that are not in the site's data files.
## If a patch changes one of these, the import diff of rulebook.txt will show it.

const MAIN_STATS := ["power", "focus", "agility", "toughness"]
const SUB_STATS := ["fitness", "cunning", "reason", "awareness", "presence"]
const MAIN_ARRAY := [5, 4, 4, 3]
const SUB_ARRAY := [5, 4, 3, 2, 1]

## Main skills and the sub stat each one uses.
const SKILLS := {
	"Athletics": "fitness", "Riding": "fitness",
	"Deception": "cunning", "Roguecraft": "cunning", "Stealth": "cunning",
	"Artifice": "reason", "Appraise": "reason", "Common Knowledge": "reason", "Flight": "reason",
	"History": "reason", "Linguistics": "reason", "Magic": "reason", "Medicine": "reason",
	"Religion": "reason",
	"Animal Husbandry": "awareness", "Insight": "awareness", "Perception": "awareness",
	"Survival": "awareness",
	"Art": "presence", "Intimidation": "presence", "Negotiation": "presence",
}

## Challenge ratings for skill checks.
const DIFFICULTY := {10: "Initiate", 15: "Professional", 20: "Expert", 25: "Specialist", 30: "Master"}

# Character creation budgets
const START_BREAKTHROUGH_EXP := 300
const START_CLASS_EXP := 1000
const START_IP := 3
const START_SKILL_POINTS := 10
const START_CLIM := 3000
const EXPERTISE_MULT := 2           # each point put into an expertise is worth 2
const CLASS_UNLOCK_IP := 1
const CLASS_EXP_PER_TIER := 100      # unlocking a class costs 100 EXP x tier
const CLASS_STEP_EXP := 100          # each of the 7 later steps
const CLASS_STEPS := 7

# Skill caps (points put in, not the bonus)
const SKILL_CAP := 15
const SKILL_CAP_RAISE := 5           # at 5000 spirit core
const SKILL_CAP_RAISE_AT := 5000
const SKYBOUND_AT := 10000           # cap removed

# Derived stat formulas
const BASE_HP := 20
const HP_PER_TOUGHNESS := 10
const BASE_MANA := 6
const BASE_RP := 2
const BASE_EVASION := 7
const BASE_POTENCY := 11
const BASE_SPEED := 20
const MAX_AP := 4
const GRUNT_AP := 2
const GRUNT_RP := 1

# Defence
const DODGE_EVASION_BONUS := 13      # Evasion = 20 + Agility before cover
const SHIELD_BLOCK_BONUS := 4        # normal shields, only while Blocking
const COVER := {
	"none": {"evasion": 0, "guard": 0},
	"low": {"evasion": 4, "guard": 0},
	"high": {"evasion": 6, "guard": 1},
	# "full" means the target can't be targeted at all
}
