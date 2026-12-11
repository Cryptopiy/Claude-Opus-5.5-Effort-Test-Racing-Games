extends Resource
## Price list of the police (data/police/fines.tres): fine in credits and heat per violation, and the text the
## arrest protocol prints. Fines are multiplied by the wanted level's fine_multiplier (data/police/level_N.tres).
## Balance: activity rewards are 300..2500 cr (ActivityBase.BASE_REWARD), so a level-1 ticket costs about a third
## of a speed trap, a typical level-3 arrest about one race and a level-5 arrest three to four races.

## Violation id -> fine in credits.
@export var fines: Dictionary = {}
## Violation id -> heat (100 heat = one wanted level at the start, see PoliceManager.HEAT_LEVELS).
@export var heat: Dictionary = {}
## Violation id -> line in the protocol.
@export var titles: Dictionary = {}
## Each violation is fined at most this many times per chase.
@export var max_count: int = 3
## Share of every later reward that is withheld while the player owes a debt.
@export var debt_share: float = 0.5
## Credits per second of chase added to the escape reward, and its cap.
@export var escape_bonus_per_s: float = 3.0
@export var escape_bonus_max: int = 600
