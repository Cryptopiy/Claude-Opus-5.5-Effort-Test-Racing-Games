extends Resource
## One wanted level (data/police/level_1.tres .. level_5.tres): how many units chase, what they are allowed to
## do and what the chase costs or pays. Read by police_manager.gd; tune the numbers in the .tres files.

@export var level: int = 1
@export var title: String = "Stop order"
## Units on the ground at once (cars; the helicopter is extra).
@export var max_units: int = 1
## Mix of the units that are sent: relative weights of patrol sedan, interceptor, heavy SUV.
@export var patrol_weight: float = 1.0
@export var interceptor_weight: float = 0.0
@export var suv_weight: float = 0.0
## Seconds between two reinforcements arriving.
@export var reinforce_delay: float = 8.0

@export_group("Tactics")
## Side pressure and careful nudges.
@export var nudge: bool = false
## PIT manoeuvre (push on the rear quarter).
@export var pit: bool = false
## Units try to get in front and brake the player down between them.
@export var box_in: bool = false
## Interceptors come from ahead.
@export var head_on: bool = false
@export var roadblocks: bool = false
@export var spikes: bool = false
@export var helicopter: bool = false
## Seconds a unit waits after a ram / PIT before it may attack again.
@export var attack_cooldown: float = 12.0
## Seconds between two roadblocks.
@export var roadblock_interval: float = 40.0
## Share of the player's traffic density that stays on the roads while the chase is at this level (1 = all of
## it). Civilian cars thin out as they leave the area, none is removed in view.
@export var traffic_cap: float = 1.0

@export_group("Escape and arrest")
## Heat per second while the police see the player (heat moves the chase up a level, see police_manager.gd).
@export var heat_rate: float = 0.0
## Seconds out of sight before the pursuit turns into a search.
@export var lose_time: float = 5.0
## Seconds the search lasts, then the cooldown.
@export var search_time: float = 18.0
@export var cooldown_time: float = 8.0
## Arrest meter per second with one unit next to the slow player.
@export var arrest_rate: float = 0.25

@export_group("Money")
@export var fine_multiplier: float = 1.0
@export var escape_reward: int = 150
