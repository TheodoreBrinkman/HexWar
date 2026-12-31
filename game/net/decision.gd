extends RefCounted
## One decision of the battle as it travels through the ordered stream (see autoload/net.gd and HexWarMatch.log):
## who made it (`team`), what kind it is and its arguments. The stream itself stays plain data, because that is what is
## replicated between machines; this is the typed view the battles read it through, so nothing indexes a Dictionary by
## string key. Kinds: "do", "target", "face", "prompt" and "left".

const DO := "do"
const TARGET := "target"
const FACE := "face"
const PROMPT := "prompt"
const LEFT := "left"

var team := 0
var kind := ""
var args: Array = []


static func make(team_: int, kind_: String, args_: Array) -> RefCounted:
	var d := new()
	d.team = team_
	d.kind = kind_
	d.args = args_
	return d


## From a stream item {team, kind, args} (extra keys such as tick are ignored; bad types fall back to empty).
static func from_dict(item: Dictionary) -> RefCounted:
	var raw = item.get("args", [])
	return make(int(item.get("team", 0)), str(item.get("kind", "")), raw if raw is Array else [])


func to_dict() -> Dictionary:
	return {"team": team, "kind": kind, "args": args}


func has_args(count: int) -> bool:
	return args.size() >= count


## Argument `i` as an int / String / Vector2i, or the fallback when it is missing or of another type.
func int_arg(i: int, fallback := 0) -> int:
	return int(args[i]) if i < args.size() and (args[i] is int or args[i] is float) else fallback


func str_arg(i: int, fallback := "") -> String:
	return args[i] if i < args.size() and args[i] is String else fallback


func vec_arg(i: int, fallback := Vector2i.ZERO) -> Vector2i:
	return args[i] if i < args.size() and args[i] is Vector2i else fallback
