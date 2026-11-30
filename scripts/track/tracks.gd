extends RefCounted
## Track layouts (original city "Shinkai" — a made-up Tokyo-flavoured bay district).
## Each control point: [x, y, z, width (full road), zone]. Closed loop, driven in order.
## Zones: "avenue" (wide boulevard under a rail viaduct), "street" (narrow neon shopping
## street), "highway" (elevated expressway with barriers), "tunnel" (covered underpass),
## "harbor" (warehouses, cranes, containers), "dock" (drift venue: industrial waterfront,
## concrete walls right at the road edge, floodlights).
## Optional keys: "shortcuts" (alleys: [x, z] polylines whose ends snap to the nearest road
## edge; AI and racing line ignore them), "district" (zone -> display name), "water_z"
## (harbour water starts beyond this z), "landmarks" (named world positions).

const SHINKAI_LOOP := {
	"name": "Shinkai Loop",
	"desc": "Viale, vicoli al neon, sopraelevata e porto. 3,4 km.",
	"laps": 3,
	"start_offset": 60.0,
	"water_z": 692.0,
	"district": {"avenue": "新海大通り  SHINKAI AVENUE", "street": "夜光通り  YAKO-DORI",
		"highway": "湾岸高架  BAYSHORE ELEVATED", "tunnel": "灯台トンネル  TODAI TUNNEL",
		"harbor": "鏡浜埠頭  KAGAMIHAMA WHARF"},
	# Parking-structure cut-through from the avenue to Yako-dori (inside of the corner).
	"shortcuts": [{"name": "立体駐車場  P-CUT", "width": 7.5, "points": [[11, -280], [22, -320], [36, -368], [54, -408], [74, -441]]}],
	"construction": [{"from": 0.905, "to": 0.95, "side": 1.0}],   ## avenue lane closure (fractions of the lap)
	"points": [
		[0, 0, 0, 20, "avenue"],
		[0, 0, -180, 20, "avenue"],
		[2, 0, -360, 20, "avenue"],
		[26, 0, -430, 16, "street"],
		[90, 0, -452, 13, "street"],
		[190, 0, -450, 13, "street"],
		[262, 0, -472, 13, "street"],
		[318, 0, -448, 13, "street"],
		[380, 0, -470, 13, "street"],
		[452, 0, -462, 14, "street"],
		[505, 1.5, -420, 15, "highway"],
		[530, 6, -330, 15, "highway"],
		[545, 11, -220, 16, "highway"],
		[575, 14, -110, 16, "highway"],
		[650, 14, -30, 16, "highway"],
		[760, 14, 10, 16, "highway"],
		[845, 14, 85, 16, "highway"],
		[870, 13, 210, 16, "highway"],
		[862, 7, 320, 16, "highway"],
		[840, 0.5, 410, 15, "tunnel"],
		[790, 0, 490, 15, "tunnel"],
		[700, 0, 545, 15, "tunnel"],
		[600, 0, 590, 18, "harbor"],
		[470, 0, 612, 18, "harbor"],
		[360, 0, 596, 18, "harbor"],
		[290, 0, 630, 18, "harbor"],
		[200, 0, 610, 16, "street"],
		[120, 0, 545, 15, "street"],
		[40, 0, 470, 18, "avenue"],
		[4, 0, 360, 20, "avenue"],
		[0, 0, 180, 20, "avenue"],
	],
}

## Compact drift venue in the waterfront warehouse district: start straight along the
## quay, a fast kink, a tight hairpin around the old crane yard, a flowing left sweeper,
## an S-chain between warehouses and a long right-hand sweeper back onto the straight.
## Concrete walls sit right at the road edge (wall-proximity drift bonus).
const KAIGAN_DRIFT := {
	"name": "Kaigan Drift",
	"desc": "Magazzini sul molo: tornante, esse e curvone. 1,2 km.",
	"laps": 3,
	"start_offset": 70.0,
	"venue": "drift",
	"ai_lat_acc": 10.0,            ## walls at the road edge: AI corners a touch slower
	"water_x": 75.0,
	"district": {"dock": "海岸倉庫街  KAIGAN DOCKS"},
	"points": [
		[0, 0, 0, 16, "dock"],
		[0, 0, -160, 16, "dock"],
		[22, 0, -215, 15, "dock"],
		[30, 0, -285, 15, "dock"],
		[24, 0, -350, 15, "dock"],
		[4, 0, -372, 15, "dock"],
		[-18, 0, -356, 15, "dock"],
		[-24, 0, -318, 15, "dock"],
		[-40, 0, -250, 15, "dock"],
		[-78, 0, -205, 15, "dock"],
		[-130, 0, -190, 14, "dock"],
		[-160, 0, -150, 14, "dock"],
		[-140, 0, -105, 14, "dock"],
		[-150, 0, -55, 14, "dock"],
		[-190, 0, -20, 15, "dock"],
		[-200, 0, 40, 16, "dock"],
		[-170, 0, 100, 16, "dock"],
		[-110, 0, 130, 16, "dock"],
		[-45, 0, 118, 16, "dock"],
		[-8, 0, 70, 16, "dock"],
	],
}


## The same city driven the other way round (clockwise in the minimap): the avenue rail line
## and the divided boulevard swap sides, the expressway is a long descent into the tunnel
## climb, the harbour comes before Yako-dori. No car-park cut (the rail line crosses it).
const SHINKAI_REV := {
	"name": "Shinkai Reverse",
	"desc": "Il loop al contrario: porto, vicoli al neon e discesa dalla sopraelevata. 3,4 km.",
	"laps": 3,
	"start_offset": 60.0,
	"water_z": 692.0,
	"district": {"avenue": "新海大通り  SHINKAI AVENUE", "street": "夜光通り  YAKO-DORI",
		"highway": "湾岸高架  BAYSHORE ELEVATED", "tunnel": "灯台トンネル  TODAI TUNNEL",
		"harbor": "鏡浜埠頭  KAGAMIHAMA WHARF"},
	"construction": [{"from": 0.93, "to": 0.965, "side": 1.0}],
	"points": [
		[0, 0, 0, 20, "avenue"],
		[0, 0, 180, 20, "avenue"],
		[4, 0, 360, 20, "avenue"],
		[40, 0, 470, 18, "avenue"],
		[120, 0, 545, 15, "street"],
		[200, 0, 610, 16, "street"],
		[290, 0, 630, 18, "harbor"],
		[360, 0, 596, 18, "harbor"],
		[470, 0, 612, 18, "harbor"],
		[600, 0, 590, 18, "harbor"],
		[700, 0, 545, 15, "tunnel"],
		[790, 0, 490, 15, "tunnel"],
		[840, 0.5, 410, 15, "tunnel"],
		[862, 7, 320, 16, "highway"],
		[870, 13, 210, 16, "highway"],
		[845, 14, 85, 16, "highway"],
		[760, 14, 10, 16, "highway"],
		[650, 14, -30, 16, "highway"],
		[575, 14, -110, 16, "highway"],
		[545, 11, -220, 16, "highway"],
		[530, 6, -330, 15, "highway"],
		[505, 1.5, -420, 15, "highway"],
		[452, 0, -462, 14, "street"],
		[380, 0, -470, 13, "street"],
		[318, 0, -448, 13, "street"],
		[262, 0, -472, 13, "street"],
		[190, 0, -450, 13, "street"],
		[90, 0, -452, 13, "street"],
		[26, 0, -430, 16, "street"],
		[2, 0, -360, 20, "avenue"],
		[0, 0, -180, 20, "avenue"],
	],
}



## Drift venue shaped like a three-leaf clover: three long left-hand sweepers joined by
## right-hand S-flicks. Never a straight: the chain never has to end.
const HOSHIMI_CLOVER := {
	"name": "Hoshimi Clover",
	"desc": "Trifoglio sul molo: tre curvoni a sinistra e tre esse. Mai un rettilineo. 0,9 km.",
	"laps": 4,
	"start_offset": 40.0,
	"venue": "drift",
	"ai_lat_acc": 10.0,
	"water_x": 190.0,
	"mood": "violet",
	"district": {"dock": "星見埠頭  HOSHIMI PIER"},
	"points": [
		[0, 0, -154, 15, "dock"],
		[31, 0, -144, 15, "dock"],
		[53, 0, -118, 15, "dock"],
		[63, 0, -86, 15, "dock"],
		[66, 0, -59, 15, "dock"],
		[71, 0, -41, 15, "dock"],
		[85, 0, -27, 15, "dock"],
		[106, 0, -11, 15, "dock"],
		[128, 0, 13, 15, "dock"],
		[140, 0, 45, 15, "dock"],
		[133, 0, 77, 15, "dock"],
		[109, 0, 98, 15, "dock"],
		[76, 0, 104, 15, "dock"],
		[43, 0, 98, 15, "dock"],
		[18, 0, 87, 15, "dock"],
		[0, 0, 82, 15, "dock"],
		[-18, 0, 87, 15, "dock"],
		[-43, 0, 98, 15, "dock"],
		[-76, 0, 104, 15, "dock"],
		[-109, 0, 98, 15, "dock"],
		[-133, 0, 77, 15, "dock"],
		[-140, 0, 45, 15, "dock"],
		[-128, 0, 13, 15, "dock"],
		[-106, 0, -11, 15, "dock"],
		[-85, 0, -27, 15, "dock"],
		[-71, 0, -41, 15, "dock"],
		[-66, 0, -59, 15, "dock"],
		[-63, 0, -86, 15, "dock"],
		[-53, 0, -118, 15, "dock"],
		[-31, 0, -144, 15, "dock"],
	],
}


## Drift venue: two slalom legs between container walls joined by two wide hairpins.
## Pure transitions: every bend flips side, the hairpins reward a long held angle.
const AKARI_SERPENT := {
	"name": "Akari Serpent",
	"desc": "Serpentone: due slalom tra i container e due tornanti larghi. 1,3 km.",
	"laps": 3,
	"start_offset": 40.0,
	"venue": "drift",
	"ai_lat_acc": 10.0,
	"water_x": 180.0,
	"mood": "toxic",
	"district": {"dock": "灯港コンテナ  AKARI CONTAINER YARD"},
	"points": [
		[0, 0, 0, 15, "dock"],
		[5, 0, -36, 15, "dock"],
		[4, 0, -72, 15, "dock"],
		[-12, 0, -108, 15, "dock"],
		[-12, 0, -144, 15, "dock"],
		[12, 0, -180, 15, "dock"],
		[18, 0, -216, 15, "dock"],
		[-5, 0, -252, 15, "dock"],
		[-17, 0, -288, 15, "dock"],
		[-1, 0, -324, 15, "dock"],
		[9, 0, -360, 15, "dock"],
		[2, 0, -396, 15, "dock"],
		[8, 0, -466, 15, "dock"],
		[32, 0, -485, 15, "dock"],
		[56, 0, -489, 15, "dock"],
		[80, 0, -485, 15, "dock"],
		[104, 0, -466, 15, "dock"],
		[112, 0, -430, 15, "dock"],
		[107, 0, -394, 15, "dock"],
		[110, 0, -358, 15, "dock"],
		[125, 0, -322, 15, "dock"],
		[121, 0, -286, 15, "dock"],
		[98, 0, -250, 15, "dock"],
		[96, 0, -214, 15, "dock"],
		[120, 0, -178, 15, "dock"],
		[129, 0, -142, 15, "dock"],
		[111, 0, -106, 15, "dock"],
		[102, 0, -70, 15, "dock"],
		[111, 0, -34, 15, "dock"],
		[104, 0, 36, 15, "dock"],
		[80, 0, 55, 15, "dock"],
		[56, 0, 59, 15, "dock"],
		[32, 0, 55, 15, "dock"],
		[8, 0, 36, 15, "dock"],
	],
}


## Drift venue: three parallel legs stacked like a ladder under the cranes, linked by two
## tight switchback hairpins, then a fast sweeping return round the outside.
const CRANE_LADDER := {
	"name": "Crane Ladder",
	"desc": "Scala di tornanti sotto le gru, poi un curvone velocissimo. 1,3 km.",
	"laps": 3,
	"start_offset": 40.0,
	"venue": "drift",
	"ai_lat_acc": 9.5,
	"water_x": 340.0,
	"mood": "amber",
	"district": {"dock": "海岸倉庫街  KAIGAN DOCKS"},
	"points": [
		[0, 0, 0, 15, "dock"],
		[70, 0, 0, 15, "dock"],
		[140, 0, 0, 15, "dock"],
		[190, 0, -4, 15, "dock"],
		[216, 0, -22, 14, "dock"],
		[214, 0, -44, 14, "dock"],
		[190, 0, -62, 14, "dock"],
		[130, 0, -62, 15, "dock"],
		[60, 0, -62, 15, "dock"],
		[24, 0, -70, 14, "dock"],
		[8, 0, -94, 14, "dock"],
		[22, 0, -118, 14, "dock"],
		[60, 0, -126, 15, "dock"],
		[130, 0, -126, 15, "dock"],
		[200, 0, -120, 15, "dock"],
		[250, 0, -100, 15, "dock"],
		[280, 0, -60, 16, "dock"],
		[286, 0, 0, 16, "dock"],
		[276, 0, 50, 16, "dock"],
		[230, 0, 84, 16, "dock"],
		[150, 0, 92, 16, "dock"],
		[70, 0, 90, 16, "dock"],
		[10, 0, 86, 15, "dock"],
		[-34, 0, 70, 14, "dock"],
		[-46, 0, 40, 14, "dock"],
		[-34, 0, 12, 15, "dock"],
	],
}


## City block street circuit: square 90-degree corners between shop fronts, two avenue
## straights. Tight for racing, ideal for drifting corner to corner.
const YAKO_BLOCKS := {
	"name": "Yako Blocks",
	"desc": "Isolati del centro: angoli a 90° tra le vetrine al neon. 1,7 km.",
	"laps": 3,
	"start_offset": 60.0,
	"mood": "neon",
	"district": {"avenue": "新海大通り  SHINKAI AVENUE", "street": "夜光通り  YAKO-DORI",
		"highway": "湾岸高架  BAYSHORE ELEVATED", "tunnel": "灯台トンネル  TODAI TUNNEL",
		"harbor": "鏡浜埠頭  KAGAMIHAMA WHARF"},
	"points": [
		[0, 0, 0, 18, "avenue"],
		[0, 0, -150, 18, "avenue"],
		[0, 0, -280, 18, "avenue"],
		[14, 0, -312, 15, "street"],
		[46, 0, -322, 14, "street"],
		[130, 0, -322, 13, "street"],
		[162, 0, -310, 13, "street"],
		[172, 0, -280, 13, "street"],
		[172, 0, -220, 13, "street"],
		[184, 0, -190, 13, "street"],
		[214, 0, -180, 13, "street"],
		[300, 0, -180, 13, "street"],
		[330, 0, -170, 13, "street"],
		[340, 0, -140, 13, "street"],
		[340, 0, -40, 14, "street"],
		[340, 0, 60, 14, "street"],
		[330, 0, 92, 14, "street"],
		[300, 0, 102, 14, "street"],
		[240, 0, 102, 13, "street"],
		[212, 0, 112, 13, "street"],
		[202, 0, 140, 13, "street"],
		[202, 0, 200, 13, "street"],
		[192, 0, 230, 13, "street"],
		[160, 0, 240, 14, "street"],
		[60, 0, 240, 16, "avenue"],
		[22, 0, 232, 18, "avenue"],
		[4, 0, 200, 18, "avenue"],
		[0, 0, 120, 18, "avenue"],
	],
}


## Fast loop: up the ramp onto the elevated bay expressway, a long flat-out arc over the
## water, down into the lighthouse tunnel and back along the wharf.
const BAYSHORE_RING := {
	"name": "Bayshore Ring",
	"desc": "Sopraelevata a tavoletta, galleria e molo. Velocità pura. 3,4 km.",
	"laps": 2,
	"start_offset": 60.0,
	"water_z": 405.0,
	"mood": "kaigan",
	"district": {"avenue": "新海大通り  SHINKAI AVENUE", "street": "夜光通り  YAKO-DORI",
		"highway": "湾岸高架  BAYSHORE ELEVATED", "tunnel": "灯台トンネル  TODAI TUNNEL",
		"harbor": "鏡浜埠頭  KAGAMIHAMA WHARF"},
	"points": [
		[0, 0, 0, 20, "avenue"],
		[0, 0, -200, 20, "avenue"],
		[10, 1.5, -380, 17, "highway"],
		[60, 7, -520, 16, "highway"],
		[160, 12, -620, 16, "highway"],
		[320, 14, -680, 16, "highway"],
		[520, 14, -690, 16, "highway"],
		[720, 14, -650, 16, "highway"],
		[880, 14, -560, 16, "highway"],
		[980, 14, -420, 16, "highway"],
		[1010, 14, -260, 16, "highway"],
		[990, 14, -100, 16, "highway"],
		[930, 12, 40, 16, "highway"],
		[850, 6, 150, 16, "highway"],
		[760, 0.5, 230, 15, "tunnel"],
		[640, 0, 290, 15, "tunnel"],
		[500, 0, 320, 18, "harbor"],
		[360, 0, 300, 18, "harbor"],
		[250, 0, 340, 18, "harbor"],
		[140, 0, 330, 16, "street"],
		[60, 0, 280, 18, "avenue"],
		[10, 0, 180, 20, "avenue"],
	],
}


## Harbour circuit: a container canyon with a chicane at each end, a fast kink by the
## quay cranes and a tight hairpin back onto the start.
const KAGAMIHAMA_WHARF := {
	"name": "Kagamihama Wharf",
	"desc": "Canyon di container, chicane e gru del porto. 1,5 km.",
	"laps": 3,
	"start_offset": 60.0,
	"water_z": 205.0,
	"mood": "amber",
	"district": {"avenue": "新海大通り  SHINKAI AVENUE", "street": "夜光通り  YAKO-DORI",
		"highway": "湾岸高架  BAYSHORE ELEVATED", "tunnel": "灯台トンネル  TODAI TUNNEL",
		"harbor": "鏡浜埠頭  KAGAMIHAMA WHARF"},
	"points": [
		[0, 0, 0, 18, "harbor"],
		[0, 0, -140, 18, "harbor"],
		[18, 0, -200, 16, "harbor"],
		[-4, 0, -250, 16, "harbor"],
		[10, 0, -320, 17, "harbor"],
		[60, 0, -360, 17, "harbor"],
		[150, 0, -360, 18, "harbor"],
		[230, 0, -340, 18, "harbor"],
		[270, 0, -300, 16, "harbor"],
		[250, 0, -250, 15, "harbor"],
		[280, 0, -200, 15, "harbor"],
		[320, 0, -160, 16, "harbor"],
		[330, 0, -80, 17, "harbor"],
		[300, 0, -20, 17, "harbor"],
		[300, 0, 60, 18, "harbor"],
		[270, 0, 110, 18, "harbor"],
		[200, 0, 130, 18, "harbor"],
		[120, 0, 110, 16, "harbor"],
		[80, 0, 140, 16, "harbor"],
		[30, 0, 130, 17, "harbor"],
		[4, 0, 80, 18, "harbor"],
	],
}


const TRACKS := {"shinkai": SHINKAI_LOOP, "kaigan": KAIGAN_DRIFT, "shinkai_rev": SHINKAI_REV,
	"clover": HOSHIMI_CLOVER, "serpent": AKARI_SERPENT, "ladder": CRANE_LADDER,
	"blocks": YAKO_BLOCKS, "bayshore": BAYSHORE_RING, "wharf": KAGAMIHAMA_WHARF}
## Track pickers: city circuits for quick races, closed venues (and the block circuit) for free drift.
const RACE_TRACKS := ["shinkai", "shinkai_rev", "blocks", "bayshore", "wharf"]
const DRIFT_TRACKS := ["kaigan", "clover", "serpent", "ladder", "blocks"]

## Sign words (generic Japanese shop words and invented names — no real brands).
const SIGN_WORDS := ["ラーメン", "カラオケ", "居酒屋", "焼肉", "寿司", "ホテル", "ゲーム", "薬局",
	"夜市", "電気街", "喫茶", "書店", "麺屋", "酒場", "古着", "写真", "時計", "漫画", "音楽",
	"中古車", "整備", "部品", "タイヤ", "洗車", "駐車場", "銭湯", "居酒", "焼鳥", "餃子", "珈琲",
	"深夜営業", "二十四時", "新海", "湾岸", "東口", "北通り", "夜光", "光速", "疾風", "雷"]
const SIGN_LATIN := ["NIGHT", "PARTS", "TUNE", "RAMEN", "KARAOKE", "24H", "ARCADE", "GARAGE",
	"MOTOR", "NEON", "HOTEL", "BAR", "AUDIO", "TIRES", "SPEED", "DRIFT", "PIT", "BOOST",
	"KAIGAN", "SHINKAI", "WANGAN", "LOOP"]
const HIGHWAY_SIGNS := [["新海", "SHINKAI"], ["湾岸線", "BAYSHORE"], ["港", "HARBOR"], ["東口", "EAST EXIT"]]
## Invented destinations for the expressway direction gantries: [kanji, romaji, km].
const GANTRY_PLACES := [["鏡浜", "KAGAMIHAMA", "2"], ["夜光台", "YAKODAI", "5"], ["星見橋", "HOSHIMI BR.", "3"],
	["灯町", "AKARICHO", "1"], ["新海港", "SHINKAI PORT", "4"], ["海岸", "KAIGAN", "6"], ["白波", "SHIRANAMI", "9"]]
## Words for the giant LED screens (original slogans, no brands).
const SCREEN_WORDS := ["夜光", "疾走", "新海", "湾岸ナイト", "限界突破", "NIGHT RUN", "SHINKAI", "BOOST", "雨の街", "光速", "深夜", "TUNE UP"]
## Painted road text.
const ROAD_TEXT := {"stop": "止まれ", "slow": "徐行", "brake": "速度落とせ", "school": "注意", "bus": "バス専用"}
## Shopping street gate, marquees and arcades (invented names).
const STREET_GATE := ["夜光通り商店街", "YAKO-DORI"]
const MARQUEE_WORDS := ["夢幻ホール", "銀河会館", "ゲーム天国", "大当り", "777", "電光館", "ARCADE", "夜遊び"]
## Invented building names (no real companies / brands).
const HOTEL_NAMES := [["ホテル月光", "HOTEL GEKKO"], ["ホテル渚", "HOTEL NAGISA"], ["新海グランド", "GRAND SHINKAI"], ["湾岸ホテル", "BAYSIDE INN"]]
const TOWER_NAMES := ["新海電機", "KAIGAN TRUST", "東湾生命", "YAKO SYSTEMS", "AOMINE", "星海商事", "ORBIT-9"]
const DEPT_NAMES := [["星空百貨店", "HOSHIZORA"], ["灯百貨店", "AKARI DEPT."], ["夜光館", "YAKO-KAN"]]
const OFFICE_ROOF := ["新海銀行", "湾岸運輸", "TUNE UP", "夜光ビル", "光速通信", "SHINKAI", "雷電", "NIGHT FM", "鏡浜建設", "疾風"]
const TENANT_WORDS := ["居酒屋", "カラオケ", "麻雀", "歯科", "整体", "英会話", "スナック", "焼肉", "バー", "占い",
	"ネイル", "塾", "囲碁", "写真館", "漫画喫茶", "ダーツ", "鍼灸", "美容室", "ラーメン", "寿司", "喫茶", "古本"]
const SHORT_WORDS := ["酒", "麺", "鮨", "宿", "湯", "茶", "肉", "本", "薬", "鳥", "餃子", "珈琲", "焼鳥", "居酒屋", "喫茶",
	"薬局", "質屋", "古着", "書店", "電器", "眼鏡", "酒場", "定食", "中華", "洋食", "花屋", "時計"]
const STATION_NAME := ["新海駅", "SHINKAI STA."]
