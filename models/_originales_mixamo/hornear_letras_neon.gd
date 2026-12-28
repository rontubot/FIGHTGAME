extends SceneTree
## Hornea el abecedario de neón de los menús: cada letra es un tubo doblado de un solo trazo.
## Guarda la distancia al centro del tubo (atlas) y el ancho de cada letra; el brillo lo pone el shader.
## Uso: godot --headless --path . -s models/_originales_mixamo/hornear_letras_neon.gd

const CAP: float = 64.0
const PAD: float = 0.5
const TOP: float = 0.70
const CELL: Vector2i = Vector2i(124, 142)
const COLS: int = 10

## Puntos «x,y[,radio]» en alturas de mayúscula; «|» separa tubos. El primer número es el ancho.
const GLYPHS: Dictionary = {
	"A": "0.70;0,1 .35,0,.10 .70,1|.13,.65 .57,.65", "B": "0.60;0,.47 0,0 .54,0,.22 .54,.47,.22 0,.47|0,.47 0,1 .60,1,.26 .60,.47,.26 .3,.47",
	"C": "0.62;.62,.24 .62,0,.30 0,0,.30 0,1,.30 .62,1,.30 .62,.76", "D": "0.64;.2,0 .64,0,.32 .64,1,.32 0,1 0,0 .2,0",
	"E": "0.52;.52,0 0,0 0,1 .52,1|0,.49 .44,.49", "F": "0.52;.52,0 0,0 0,1|0,.49 .44,.49",
	"G": "0.64;.64,.22 .64,0,.30 0,0,.30 0,1,.30 .64,1,.30 .64,.54 .38,.54", "H": "0.62;0,0 0,1|.62,0 .62,1|0,.49 .62,.49",
	"I": "0.0;0,0 0,1", "J": "0.48;.48,0 .48,1,.26 0,1,.26 0,.72", "K": "0.60;0,0 0,1|.56,0 0,.58|.21,.37 .60,1", "L": "0.50;0,0 0,1 .50,1",
	"M": "0.80;0,1 0,0 .40,.62 .80,0 .80,1", "N": "0.64;0,1 0,0 .64,1 .64,0", "O": "0.68;.34,0 .68,0,.32 .68,1,.32 0,1,.32 0,0,.32 .34,0",
	"P": "0.58;0,1 0,0 .58,0,.27 .58,.55,.27 0,.55", "Q": "0.68;.34,0 .68,0,.32 .68,1,.32 0,1,.32 0,0,.32 .34,0|.44,.74 .72,1.06",
	"R": "0.60;0,1 0,0 .58,0,.27 .58,.55,.27 0,.55|.30,.55 .60,1", "S": "0.58;.57,.22 .57,0,.25 0,0,.25 0,.48,.24 .58,.48,.25 .58,1,.26 0,1,.26 0,.77",
	"T": "0.64;0,0 .64,0|.32,0 .32,1", "U": "0.64;0,0 0,1,.32 .64,1,.32 .64,0", "V": "0.68;0,0 .34,1,.08 .68,0", "W": "0.92;0,0 .24,1 .46,.28 .68,1 .92,0",
	"X": "0.62;0,0 .62,1|.62,0 0,1", "Y": "0.64;0,0 .32,.50 .64,0|.32,.50 .32,1", "Z": "0.58;0,0 .58,0 0,1 .58,1",
	"0": "0.60;.30,0 .60,0,.29 .60,1,.29 0,1,.29 0,0,.29 .30,0", "1": "0.22;0,.20 .22,0 .22,1", "2": "0.58;0,.24 0,0,.27 .56,0,.27 .56,.44,.22 0,1 .58,1",
	"3": "0.58;0,.20 0,0,.25 .55,0,.25 .55,.47,.23 .22,.47|.22,.47 .58,.47,.26 .58,1,.26 0,1,.26 0,.80", "4": "0.62;.46,1 .46,0 0,.70 .62,.70",
	"5": "0.58;.52,0 .04,0 .02,.42 .58,.42,.27 .58,1,.27 0,1,.26 0,.80", "6": "0.58;.55,.18 .55,0,.26 0,0,.28 0,1,.28 .58,1,.28 .58,.43,.26 .02,.43",
	"7": "0.56;0,0 .56,0 .18,1", "8": "0.58;.28,0 .54,0,.23 .54,.47,.23 .03,.47,.23 .03,0,.23 .28,0|.28,.47 .58,.47,.26 .58,1,.26 0,1,.26 0,.47,.26 .28,.47",
	"9": "0.58;.03,.82 .03,1,.26 .58,1,.28 .58,0,.28 0,0,.28 0,.57,.26 .56,.57",
	"?": "0.52;0,.24 0,0,.25 .52,0,.25 .52,.46,.22 .24,.46,.12 .24,.72|.24,1 .24,1.001", "¿": "0.52;.52,.76 .52,1,.25 0,1,.25 0,.54,.22 .28,.54,.12 .28,.28|.28,0 .28,.001",
	"!": "0.0;0,0 0,.70|0,1 0,1.001", "¡": "0.0;0,.30 0,1|0,0 0,.001", "-": "0.34;0,.52 .34,.52", ".": "0.0;0,1 0,1.001", ",": "0.08;.08,.97 0,1.16",
	":": "0.0;0,.32 0,.321|0,.86 0,.861", "/": "0.42;.42,-.04 0,1.04", "(": "0.20;.20,-.08 0,.12,.2 0,.88,.2 .20,1.08", ")": "0.20;0,-.08 .20,.12,.2 .20,.88,.2 0,1.08",
	"'": "0.0;0,0 0,.22", "+": "0.44;0,.55 .44,.55|.22,.33 .22,.77", "%": "0.70;.62,0 .08,1|.13,.02 .13,.24|.57,.76 .57,.98", "_": "0.50;0,1.06 .50,1.06",
	"·": "0.0;0,.52 0,.521", "▸": "0.42;0,.16 .42,.52 0,.88", "◂": "0.42;.42,.16 0,.52 .42,.88", "#": "0.60;.18,.1 .10,.9|.48,.1 .40,.9|0,.34 .60,.34|0,.66 .60,.66",
}
const ACUTE: String = "|%.3f,-.15 %.3f,-.31"


func _init() -> void:
	var all: Dictionary = GLYPHS.duplicate()
	for pair: String in ["ÁA", "ÉE", "ÍI", "ÓO", "ÚU"]:
		var x: float = float(String(GLYPHS[pair[1]]).get_slice(";", 0)) * 0.5
		all[pair[0]] = String(GLYPHS[pair[1]]) + ACUTE % [x - 0.05, x + 0.11]
	all["Ü"] = String(GLYPHS["U"]) + "|.18,-.20 .18,-.201|.46,-.20 .46,-.201"
	all["Ñ"] = String(GLYPHS["N"]) + "|.10,-.16 .10,-.27,.09 .32,-.27,.08 .32,-.16,.08 .54,-.16,.09 .54,-.27"
	var keys: Array = all.keys()
	var rows: int = ceili(float(keys.size()) / COLS)
	var atlas: Image = Image.create(CELL.x * COLS, CELL.y * rows, false, Image.FORMAT_L8)
	var meta: Dictionary = {}
	for i: int in range(keys.size()):
		var spec: String = String(all[keys[i]])
		var origin: Vector2i = Vector2i(i % COLS, i / COLS) * CELL
		_bake(atlas, origin, _tubes(spec.get_slice(";", 1)))
		meta[keys[i]] = [origin.x, origin.y, spec.get_slice(";", 0).to_float()]
	atlas.save_png("res://assets/ui/neon/neon_letras.png")
	var f: FileAccess = FileAccess.open("res://data/ui/neon_letras.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"cap": CAP, "pad": PAD, "top": TOP, "cell": [CELL.x, CELL.y], "glyphs": meta}, "\t"))
	f.close()
	print("%d letras, atlas %s" % [keys.size(), atlas.get_size()])
	quit()


func _tubes(text: String) -> PackedVector2Array:
	var segs: PackedVector2Array = PackedVector2Array()
	for part: String in text.split("|"):
		var pts: Array[Vector3] = []
		for p: String in part.split(" "):
			var n: PackedStringArray = p.split(",")
			pts.append(Vector3(n[0].to_float(), n[1].to_float(), n[2].to_float() if n.size() > 2 else 0.05))
		var line: PackedVector2Array = PackedVector2Array([Vector2(pts[0].x, pts[0].y)])
		for i: int in range(1, pts.size() - 1):
			var a: Vector2 = Vector2(pts[i - 1].x, pts[i - 1].y)
			var b: Vector2 = Vector2(pts[i].x, pts[i].y)
			var c: Vector2 = Vector2(pts[i + 1].x, pts[i + 1].y)
			var r: float = minf(pts[i].z, minf(a.distance_to(b), b.distance_to(c)) * 0.5)
			var s: Vector2 = b + (a - b).normalized() * r
			var e: Vector2 = b + (c - b).normalized() * r
			for k: int in range(7):
				line.append(s.bezier_interpolate(s.lerp(b, 0.5523), e.lerp(b, 0.5523), e, k / 6.0))
		line.append(Vector2(pts[-1].x, pts[-1].y))
		for i: int in range(line.size() - 1):
			segs.append(line[i])
			segs.append(line[i + 1])
	return segs


func _bake(img: Image, origin: Vector2i, segs: PackedVector2Array) -> void:
	var dist: PackedFloat32Array = PackedFloat32Array()
	dist.resize(CELL.x * CELL.y)
	dist.fill(PAD)
	for i: int in range(0, segs.size(), 2):
		var a: Vector2 = segs[i]
		var ab: Vector2 = segs[i + 1] - a
		var len2: float = maxf(ab.length_squared(), 1e-9)
		var box: Rect2 = Rect2(a, Vector2.ZERO).expand(segs[i + 1]).grow(PAD)
		for y: int in range(maxi(0, int((box.position.y + TOP) * CAP)), mini(CELL.y, int((box.end.y + TOP) * CAP) + 1)):
			for x: int in range(maxi(0, int((box.position.x + PAD) * CAP)), mini(CELL.x, int((box.end.x + PAD) * CAP) + 1)):
				var p: Vector2 = Vector2((x + 0.5) / CAP - PAD, (y + 0.5) / CAP - TOP) - a
				var d: float = (p - ab * clampf(p.dot(ab) / len2, 0.0, 1.0)).length()
				if d < dist[y * CELL.x + x]:
					dist[y * CELL.x + x] = d
	for y: int in range(CELL.y):
		for x: int in range(CELL.x):
			var v: float = dist[y * CELL.x + x] / PAD
			img.set_pixel(origin.x + x, origin.y + y, Color(v, v, v))
