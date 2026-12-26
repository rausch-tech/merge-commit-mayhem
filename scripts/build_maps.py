"""Builds maps/office_complex.json and maps/datacenter.json from room plans.

Usage:
    uv run python scripts/build_maps.py            # both maps
    uv run python scripts/build_maps.py datacenter

Deterministic: the same script always writes the same JSON. The copies the
Godot client bundles (godot-3d/maps) are written along. Both files stay
ordinary maps, the editor under /editor opens and saves them like any other.

Rules for changes: blocking furniture either touches its neighbour or leaves a
lane of at least 160 px, halls are wider than the vision diameter (1240 px),
and no corridor runs straight across the map. scripts/map_metrics.py checks it.
"""

from __future__ import annotations

import sys
from collections.abc import Iterable
from pathlib import Path
from typing import Any, Final

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT))

from app.game.game_map import save_map  # noqa: E402
from app.game.kinds_registry import get_kinds_registry  # noqa: E402

Obj = dict[str, Any]
RACK: Final[int] = 82  # pitch of racks standing side by side
CRATE: Final[int] = 70
DESK: Final[int] = 112


class Plan:
    """Collects the parts of one map."""

    def __init__(self, map_id: str, name: str, prefix: str, width: int, height: int) -> None:
        self.map_id = map_id
        self.prefix = prefix
        self.kinds = get_kinds_registry()
        self.objects: list[Obj] = []
        self.raw: dict[str, Any] = {
            "name": name,
            "size": {"width": width, "height": height},
            "rooms": [],
            "doors": [],
            "spawnPoints": [],
            "taskAnchors": [],
            "sabotagePanels": [],
            "vents": [],
            "mapObjects": self.objects,
            "warRoomId": "",
        }

    # -- structure ----------------------------------------------------------

    def room(
        self, room_id: str, title: str, rect: tuple[int, int, int, int], color: str, floor: str
    ) -> None:
        x, y, width, height = rect
        self.raw["rooms"].append(
            {
                "id": room_id,
                "title": title,
                "x": x,
                "y": y,
                "width": width,
                "height": height,
                "color": color,
                "floorMaterial": floor,
            }
        )

    def door(
        self,
        door_id: str,
        a: str,
        b: str,
        position: int,
        width: int = 240,
        kind: str = "office_door",
    ) -> None:
        self.raw["doors"].append(
            {
                "id": door_id,
                "betweenRoomA": a,
                "betweenRoomB": b,
                "position": position,
                "width": width,
                "doorKind": kind,
            }
        )

    def spawns(self, *points: tuple[int, int]) -> None:
        self.raw["spawnPoints"] = [{"x": x, "y": y} for x, y in points]

    def vents(self, **spots: tuple[int, int]) -> None:
        """Every vent leads to every other one."""
        self.raw["vents"] = [
            {"id": v, "x": x, "y": y, "connectedTo": [o for o in spots if o != v]}
            for v, (x, y) in spots.items()
        ]

    def fuse_box(self, sabotage: str, x: int, y: int) -> None:
        """Repair panel without furniture, the clients draw a fuse box."""
        self.raw["sabotagePanels"].append({"sabotageId": sabotage, "x": x, "y": y})

    # -- single objects -----------------------------------------------------

    def put(
        self,
        kind: str,
        x: float,
        y: float,
        *,
        w: int | None = None,
        h: int | None = None,
        rot: int = 0,
        task: tuple[str, str] | None = None,
        repairs: str | None = None,
    ) -> None:
        """One object, sizes and blocking from maps/kinds.json. ``task`` is
        (task id, object type) and also writes the task anchor."""
        spec = self.kinds[kind]
        width, height = spec["default_size"]
        obj: Obj = {
            "id": f"{self.prefix}-{len(self.objects) + 1}",
            "x": x,
            "y": y,
            "width": w or width,
            "height": h or height,
            "kind": kind,
            "rotation": rot,
            "blocksMovement": spec["blocks_movement"],
        }
        if task is not None:
            obj["taskId"], obj["objectType"] = task
            self.raw["taskAnchors"].append(
                {"taskId": task[0], "x": x, "y": y, "objectType": task[1]}
            )
        if repairs is not None:
            obj["sabotageRepairId"] = repairs
            self.raw["sabotagePanels"].append({"sabotageId": repairs, "x": x, "y": y})
        self.objects.append(obj)

    def many(self, kind: str, *points: tuple[float, float], **options: Any) -> None:
        for x, y in points:
            self.put(kind, x, y, **options)

    # -- groups -------------------------------------------------------------

    def desk(
        self,
        x: int,
        y: int,
        *,
        kind: str = "desk",
        screens: int = 1,
        mug: bool = True,
        lamp: bool = True,
        **binding: Any,
    ) -> None:
        """Workplace: desk, chair on the south side, screens, small things."""
        self.put(kind, x, y, **binding)
        self.put("chair_desk", x, y + 70)
        for i in range(screens):
            self.put("monitor", x + (i - (screens - 1) / 2) * (64 if screens == 2 else 40), y - 22)
        self.put("keyboard", x, y + 8)
        if mug:
            self.put("mug", x + 38, y + 5)
        if lamp:
            self.put("lamp_desk", x - 38, y - 8)

    def bench(self, x: int, y: int, count: int, *, kind: str = "desk") -> None:
        """Desks side by side. Screens, mugs and lamps vary along the row."""
        for i in range(count):
            at = round(x + (i - (count - 1) / 2) * DESK)
            self.desk(at, y, kind=kind, screens=1 + (i + y) % 2, mug=i % 2 == 0, lamp=i % 2 == 1)

    def lounge(
        self, x: int, y: int, *, table: tuple[int, int] = (200, 90), stools: int = 4
    ) -> None:
        w, h = table
        self.put("rug", x, y, w=w + 180, h=h + 130)
        self.put("meeting_table", x, y, w=w, h=h)
        self.put("mug", x - 25, y - 8)
        self.put("mug", x + 30, y + 10)
        for i in range(stools // 2):
            sx = x + (i - (stools // 2 - 1) / 2) * (w * 0.62)
            self.put("chair_stool", sx, y - h / 2 - 34)
            self.put("chair_stool", sx, y + h / 2 + 34)

    def dining(self, x: int, y: int, *, w: int = 360, seat: str = "chair_stool") -> None:
        self.put("rug", x, y, w=w + 90, h=250)
        self.put("meeting_table", x, y, w=w, h=120)
        for dx in (-0.36, 0.0, 0.36):
            self.put(seat, x + dx * w, y - 86)
            self.put(seat, x + dx * w, y + 86)
        self.put("mug", x - 0.36 * w, y - 25)
        self.put("mug", x, y + 25)
        self.put("mug", x + 0.36 * w, y - 20)
        self.put("lamp_desk", x + 0.18 * w, y)

    def row(self, kind: str, x: int, y: int, count: int, pitch: int, **options: Any) -> None:
        """``count`` objects from left to right, the first one centred on x."""
        self.many(kind, *((x + i * pitch, y) for i in range(count)), **options)

    def column(self, kind: str, x: int, y: int, count: int, pitch: int, **options: Any) -> None:
        self.many(kind, *((x, y + i * pitch) for i in range(count)), **options)

    def pictures(self, y: int, xs: Iterable[int]) -> None:
        self.many("picture_frame", *((x, y) for x in xs))

    def pallet(self, x: int, y: int, cols: int = 3, rows: int = 2) -> None:
        for r in range(rows):
            self.row(
                "crate",
                round(x - (cols - 1) * CRATE / 2),
                y + round((r - (rows - 1) / 2) * CRATE),
                cols,
                CRATE,
            )

    def crates(self, x: int, y: int) -> None:
        """Three crates pushed into a heap."""
        self.many("crate", (x, y), (x + 60, y), (x + 30, y - 50))

    def write(self) -> None:
        payload = save_map(self.map_id, self.raw)
        source = REPO_ROOT / "maps" / f"{self.map_id}.json"
        bundled = REPO_ROOT / "godot-3d" / "maps" / f"{self.map_id}.json"
        bundled.write_bytes(source.read_bytes())
        print(f"{self.map_id}: {len(payload.rooms)} rooms, {len(payload.map_objects)} objects")


# --- office ---------------------------------------------------------------------


def office() -> Plan:
    """Two corridor systems meet only through the war room and the two halls:

    reception | open space (hall)        | open space east | meeting room
              | corridor > corridor west | war room | corridor east > copy corner
    server room (hall)  | kitchen (hall)            | legacy basement
    supply room (tight) |                           |
    """
    p = Plan("office_complex", "office-complex", "oc", 6400, 3800)
    p.raw["warRoomId"] = "war_room"
    p.room("reception", "Reception", (0, 0, 1100, 1750), "#3a4a5a", "office")
    p.room("open_space", "Open Space West", (1100, 0, 2400, 1250), "#3a4560", "office")
    p.room("open_space_east", "Open Space East", (3500, 0, 1500, 1250), "#3a4560", "office")
    p.room("meeting_room", "Meeting Room", (5000, 0, 1400, 1500), "#5a3a70", "office")
    p.room("corridor", "Corridor", (1100, 1250, 1300, 500), "#26303c", "office")
    p.room("corridor_west", "Corridor West", (2400, 1250, 500, 1300), "#26303c", "office")
    p.room("war_room", "War Room", (2900, 1250, 1600, 1300), "#2a607a", "office")
    p.room("corridor_east", "Corridor East", (4500, 1250, 500, 1300), "#26303c", "office")
    p.room("copy_corner", "Copy Corner", (5000, 1500, 1400, 500), "#26303c", "office")
    p.room("server_room", "Server Room", (0, 1750, 2400, 1300), "#2a4a70", "server")
    p.room("kitchen", "Kitchen", (2400, 2550, 2600, 1250), "#7a5030", "kitchen")
    p.room("legacy_basement", "Legacy Basement", (5000, 2000, 1400, 1800), "#3a6a3a", "legacy")
    p.room("supply_room", "Supply Room", (0, 3050, 2400, 750), "#4a4438", "legacy")

    p.door("d1", "corridor", "reception", 1500, 300)
    p.door("d2", "corridor", "open_space", 1700)
    p.door("d3", "corridor_east", "open_space_east", 4630)
    p.door("d4", "copy_corner", "meeting_room", 5900)
    p.door("d5", "corridor", "server_room", 2080)
    p.door("d6", "corridor_west", "war_room", 1860)
    p.door("d7", "corridor_west", "kitchen", 2650, 300)
    p.door("d8", "copy_corner", "legacy_basement", 5400)
    p.door("d9", "open_space", "reception", 600)
    p.door("d10", "open_space", "open_space_east", 340)
    p.door("d11", "meeting_room", "open_space_east", 850)
    p.door("d12", "server_room", "corridor_west", 2190)
    p.door("d13", "kitchen", "war_room", 4100)
    p.door("d14", "kitchen", "legacy_basement", 3300)
    p.door("d15", "reception", "server_room", 550)
    p.door("d16", "open_space", "war_room", 3200)
    p.door("d17", "corridor_east", "war_room", 2300)
    p.door("d18", "corridor_east", "kitchen", 4870)
    p.door("d19", "kitchen", "server_room", 2800)
    p.door("d22", "server_room", "supply_room", 536)
    p.door("d23", "supply_room", "kitchen", 3530)
    p.door("d20", "corridor", "corridor_west", 1500, 460, "none")
    p.door("d21", "corridor_east", "copy_corner", 1750, 460, "none")

    p.spawns(
        (1900, 430), (2350, 430), (2700, 820), (3700, 640), (4100, 820), (4600, 430),
        (550, 620), (5350, 420), (1750, 1100), (3200, 1100), (5900, 1100), (1750, 1500),
    )  # fmt: skip
    p.vents(v_open=(3230, 760), v_server=(1680, 2385), v_legacy=(6260, 3640), v_supply=(2280, 3150))
    p.fuse_box("lights_out", 150, 3640)

    # Reception: counter, two waiting areas, parcels for people on holiday.
    p.desk(420, 330, kind="desk_large", screens=2)
    p.desk(602, 330, kind="desk_large", screens=1)
    p.column("cabinet", 50, 48, 4, 80)
    p.pictures(40, (300, 510, 720, 930))
    p.put("monitoring_panel", 900, 70)
    p.lounge(300, 860)
    p.lounge(790, 1130)
    p.put("coffee_machine", 80, 1160)
    p.row("crate", 43, 1705, 4, CRATE)
    p.row("crate", 43, 1635, 2, CRATE)
    p.put("cabinet", 1050, 1290)
    p.put("rug", 550, 1560, w=300, h=180)
    p.many(
        "plant_cactus",
        (60, 500),
        (60, 720),
        (1040, 420),
        (1040, 780),
        (1040, 60),
        (820, 1690),
        (1040, 1690),
    )
    p.many("plant_cactus", (500, 690), (100, 1330))
    p.many("lamp_desk", (300, 860), (790, 1130))

    # Open space west: rows of desks around a lounge, wider than anyone sees.
    for x in (1500, 2000, 2500, 3000):
        p.bench(x, 220, 3 if x in (2000, 2500) else 2)
    p.desk(1520, 640, screens=3, task=("fix_unit_tests", "qa_terminal"))
    p.desk(1632, 640, screens=1)
    p.lounge(2050, 660, table=(240, 110))
    p.lounge(2520, 640, table=(240, 110))
    p.row("cabinet", 2930, 650, 3, 80)
    p.row("plant_cactus", 2930, 725, 2, 90)
    p.bench(2060, 960, 3)
    p.bench(2620, 960, 3)
    p.desk(1330, 960)
    p.row("cabinet", 1150, 1200, 3, 80)
    p.row("cabinet", 1900, 1202, 2, 80)
    p.put("presentation_screen", 2350, 1205, w=240)
    p.pictures(40, (1250, 1720, 2250, 2740, 3250))
    p.row("plant_cactus", 2560, 1205, 4, 90)
    p.many(
        "plant_cactus",
        (1150, 60),
        (1150, 420),
        (1150, 780),
        (3440, 60),
        (3440, 640),
        (3440, 1190),
        (1480, 1200),
    )
    p.put("monitoring_panel", 1250, 75)

    # Open space east: reviewers' corner.
    p.bench(3840, 220, 2)
    p.bench(4270, 220, 2)
    p.bench(4700, 220, 2)
    p.desk(4370, 620, screens=3, task=("review_pr", "git_terminal"))
    p.desk(4482, 620)
    p.desk(3900, 620)
    p.bench(3780, 960, 2)
    p.lounge(4270, 980, table=(240, 110))
    p.row("cabinet", 3552, 1202, 4, 80)
    p.row("cabinet", 4872, 560, 2, 80)
    p.pictures(40, (3700, 4150, 4590, 4940))
    p.row("plant_cactus", 4120, 1200, 4, 90)
    p.many(
        "plant_cactus",
        (3560, 60),
        (3560, 700),
        (4940, 480),
        (4940, 1100),
        (4940, 660),
        (4560, 1190),
    )
    p.put("presentation_screen", 3960, 1205)

    # Meeting room: boardroom table, workshop corner, sideboard.
    p.put("presentation_screen", 5700, 110, w=300, task=("reduce_scope", "meeting_screen"))
    p.put("rug", 5700, 540, w=800, h=340)
    p.put("meeting_table", 5700, 540, w=600, h=160)
    for dx in (-240, -120, 0, 120, 240):
        p.many("chair_meeting", (5700 + dx, 430), (5700 + dx, 650))
    p.many(
        "mug",
        *(
            (5700 + dx, 540 + dy)
            for dx, dy in ((-240, -45), (-120, 45), (0, -45), (120, 45), (240, -45))
        ),
    )
    p.many("lamp_desk", (5520, 540), (5880, 540))
    p.lounge(5380, 1190, table=(200, 100))
    p.put("presentation_screen", 5130, 1080, w=160)
    p.lounge(6130, 1130)
    p.column("cabinet", 6350, 420, 4, 80)
    p.row("cabinet", 5048, 1450, 6, 80)
    p.put("coffee_machine", 6330, 780)
    p.pictures(40, (5180, 5400, 6000, 6220))
    p.many(
        "plant_cactus",
        (5060, 60),
        (6340, 60),
        (5060, 640),
        (6340, 1440),
        (5700, 1440),
        (6120, 1440),
        (5060, 1300),
    )
    p.put("monitoring_panel", 5200, 80)

    # Corridors: everything hugs the walls.
    p.put("rug", 1700, 1500, w=300, h=170)
    p.row("chair_stool", 1330, 1300, 3, 60)
    p.put("coffee_machine", 2230, 1330)
    p.pictures(1290, (1240, 1480, 1950, 2110))
    p.row("cabinet", 1148, 1702, 3, 80)
    p.many("plant_cactus", (1150, 1300), (1370, 1690), (1700, 1690), (1900, 1690), (2330, 1690))
    p.put("monitoring_panel", 1500, 1690)

    p.put("rug", 2650, 1950, w=200, h=340)
    p.put("rug", 2650, 2410, w=280, h=160)
    p.pictures(1290, (2500, 2640, 2790))
    p.column("cabinet", 2850, 1300, 4, 80)
    p.column("chair_stool", 2450, 1840, 3, 60)
    p.many(
        "plant_cactus",
        (2450, 1300),
        (2850, 2030),
        (2850, 2110),
        (2450, 2350),
        (2850, 2490),
        (2450, 2490),
    )
    p.put("cabinet", 2850, 2250)

    p.put("rug", 4750, 1400, w=280, h=160)
    p.put("rug", 4750, 2100, w=200, h=340)
    p.pictures(1290, (4560, 4930))
    p.column("cabinet", 4550, 1460, 3, 80)
    p.column("chair_stool", 4950, 2090, 3, 60)
    p.put("coffee_machine", 4570, 1740)
    p.many(
        "plant_cactus",
        (4950, 1330),
        (4550, 1860),
        (4550, 2110),
        (4950, 2290),
        (4950, 2490),
        (4550, 2490),
    )
    p.many("crate", (4545, 1980), (4545, 2050))

    # Copy corner: printers, paper, a queue nobody understands.
    p.put("monitoring_panel", 5200, 1560)
    p.row("cabinet", 5400, 1550, 4, 80)
    p.row("mug", 5410, 1545, 2, 160)
    p.pictures(1540, (6100, 6250))
    p.row("crate", 5640, 1955, 4, CRATE)
    p.many("crate", (6355, 1955), (6285, 1955))
    p.put("desk_large", 5975, 1950)
    p.put("rug", 5900, 1720, w=300, h=170)
    p.put("rug", 5400, 1850, w=280, h=160)
    p.row("chair_stool", 6300, 1640, 1, 60)
    p.many("plant_cactus", (6340, 1560), (5180, 1940), (6340, 1780), (5250, 1950), (6170, 1945))

    # War room: console, war table with space for a full circle, two crews.
    p.put("presentation_screen", 3700, 1290, w=300)
    p.put("monitoring_panel", 3440, 1310)
    p.put("monitoring_panel", 3960, 1310)
    p.desk(
        3700, 1460, kind="desk_large", screens=3,
        task=("write_release_notes", "release_console"), repairs="comms_outage",
    )  # fmt: skip
    p.put("rug", 3700, 1960, w=560, h=300)
    p.put("meeting_table", 3700, 1960, w=360, h=120)
    for dx in (-120, 0, 120):
        p.many("chair_meeting", (3700 + dx, 1875), (3700 + dx, 2045))
        p.put("mug", 3700 + dx, 1960)
    p.many("lamp_desk", (3560, 1970), (3840, 1950))
    p.bench(3180, 2260, 2)
    p.bench(4215, 1700, 2)
    p.column("cabinet", 2950, 1300, 4, 80)
    p.row("cabinet", 3290, 2502, 4, 80)
    p.put("presentation_screen", 3760, 2505)
    p.many("server_rack", (4452, 1310), (4370, 1310))
    p.pictures(1290, (3000, 4180))
    p.many(
        "plant_cactus",
        (2960, 1640),
        (2960, 2490),
        (4440, 1490),
        (4440, 2490),
        (4440, 2110),
        (3660, 2490),
        (3880, 2490),
    )

    # Server hall: two aisles between racks. The vent sits in the middle one.
    p.put("monitoring_panel", 280, 2130, task=("analyze_logs", "monitoring_panel"))
    p.put("monitoring_panel", 490, 2130)
    p.bench(330, 2420, 2)
    p.desk(1300, 1960, screens=3, task=("repair_deployment", "ci_console"))
    p.desk(1412, 1960, screens=2)
    p.put("monitoring_panel", 1080, 1960)
    for y in (2230, 2540):
        p.row("server_rack", 760, y, 6, RACK)
        p.row("server_rack", 1450, y, 7, RACK)
    p.row("server_rack", 700, 2992, 7, RACK)
    p.row("server_rack", 1450, 2992, 7, RACK)
    p.column("server_rack", 50, 1810, 2, 102)
    p.column("server_rack", 50, 2788, 3, 102)
    p.row("cabinet", 132, 3002, 4, 80)
    p.row("crate", 800, 1793, 5, CRATE)
    p.row("crate", 835, 1863, 2, CRATE)
    p.row("crate", 2215, 3007, 3, CRATE)
    p.row("cabinet", 2272, 1802, 2, 78)
    p.put("cabinet", 2350, 2420)
    p.pictures(1790, (260, 1150, 1330, 1550))
    p.many("crate", (2355, 2500), (2355, 2570))
    p.put("rug", 1356, 2010, w=380, h=180)
    p.put("lamp_desk", 520, 2130)

    # Supply room: shelves up to the ceiling, the fuse box at the far end.
    p.row("cabinet", 745, 3099, 14, 80)
    p.row("cabinet", 420, 3425, 9, 80)
    p.row("cabinet", 1300, 3425, 10, 80)
    p.row("crate", 400, 3764, 7, CRATE)
    p.row("cabinet", 895, 3759, 5, 80)
    p.row("crate", 1550, 3764, 8, CRATE)
    p.crates(60, 3160)
    p.pictures(3090, (220, 330, 2050))
    p.many("lamp_desk", (745, 3099), (1610, 3099), (660, 3425), (1530, 3425), (1850, 3425))
    p.many("mug", (905, 3099), (500, 3425), (1690, 3425))
    p.many("plant_cactus", (60, 3340), (2340, 3740))
    p.put("rug", 1180, 3425, w=130, h=200)
    p.put("chair_stool", 60, 3480)

    # Kitchen: counter along the north wall, coffee island, canteen.
    p.put("fridge", 2880, 2625)
    p.put("fridge", 2980, 2625)
    p.put("kitchen_counter", 3190, 2600)
    p.put("kitchen_sink", 3410, 2600)
    p.put("kitchen_counter", 3630, 2600)
    p.put("kitchen_counter", 3860, 2600, w=140)
    p.row("mug", 3080, 2585, 4, 70)
    p.row("mug", 3530, 2585, 4, 80)
    p.put("kitchen_counter", 3380, 2950, w=480)
    p.many("mug", (3230, 2940), (3330, 2960), (3520, 2945))
    p.put("coffee_machine", 3690, 2960, task=("refill_coffee", "coffee_machine"))
    p.row("chair_stool", 3200, 3020, 5, 90)
    p.put("rug", 3690, 3040, w=300, h=170)
    for x in (2860, 3500, 4140):
        p.dining(x, 3290)
        p.dining(x, 3570)
    p.lounge(4680, 2960)
    p.lounge(4640, 3590)
    p.column("cabinet", 4950, 3480, 2, 80)
    p.row("cabinet", 4310, 2600, 3, 80)
    p.put("coffee_machine", 2480, 3080)
    p.column("cabinet", 2450, 3180, 3, 80)
    p.pictures(2590, (2480, 3300, 3560, 4560))
    p.many(
        "plant_cactus",
        (2460, 2620),
        (2460, 3000),
        (2460, 3740),
        (2560, 3740),
        (3180, 3745),
        (3820, 3745),
        (4460, 3745),
    )
    p.many("plant_cactus", (4940, 3100), (4940, 3640), (4940, 3740), (4940, 2860), (4560, 2620))

    # Legacy basement: crate walls, narrow lanes, one vent nobody mentions.
    p.row("crate", 5655, 2435, 11, CRATE)
    p.row("crate", 5043, 2795, 5, CRATE)
    p.row("crate", 5565, 2795, 6, CRATE)
    p.row("crate", 5655, 3150, 11, CRATE)
    p.desk(5880, 2200, kind="old_workstation")
    p.desk(6180, 2200, kind="old_workstation")
    p.desk(5230, 2550, kind="old_workstation")
    p.desk(
        6140,
        2920,
        kind="old_workstation",
        screens=1,
        task=("calm_legacy_service", "legacy_terminal"),
    )
    p.desk(5290, 3040, kind="old_workstation")
    p.desk(5560, 3490, kind="old_workstation")
    p.desk(5900, 3490, kind="old_workstation", lamp=False)
    p.row("cabinet", 5200, 3752, 7, 80)
    p.crates(6040, 3755)
    p.crates(5060, 3755)
    p.column("cabinet", 6350, 3230, 2, 80)
    p.crates(6290, 2095)
    p.column("cabinet", 5050, 2050, 3, 80)
    p.put("coffee_machine", 6330, 2560)
    p.pictures(2040, (5600, 5760, 6050))
    p.pictures(3205, (5760, 5960, 6160))
    p.put("rug", 5730, 3530, w=600, h=200)
    p.many("plant_cactus", (5060, 2330), (5060, 3480))
    return p


# --- data centre ----------------------------------------------------------------


def datacenter() -> Plan:
    """A corridor bends around the meeting room, hall A closes the ring:

    reception | noc             | break room           | loading bay (hall)
    tape      | cooling | west  | corridor    | east   |
    archive   | plant   |       | meeting room|        | server hall B (hall)
    battery room      | server hall A (hall)           |
    """
    p = Plan("datacenter", "datacenter", "dc", 6100, 3750)
    p.raw["warRoomId"] = "meeting_room"
    p.room("reception", "Reception", (0, 0, 1000, 1100), "#3a4a5a", "office")
    p.room("noc", "NOC", (1000, 0, 1600, 1100), "#2a4a70", "server")
    p.room("meeting_room", "Meeting Room", (2650, 1550, 1200, 1000), "#5a3a70", "office")
    p.room("break_room", "Break Room", (2600, 0, 1700, 1100), "#7a5030", "kitchen")
    p.room("tape_archive", "Tape Archive", (0, 1100, 1000, 1450), "#3a6a3a", "legacy")
    p.room("loading_bay", "Loading Bay", (4300, 0, 1800, 1750), "#3f4754", "server")
    p.room("corridor", "Corridor", (2200, 1100, 1650, 450), "#26303c", "office")
    p.room("corridor_west", "Corridor West", (2200, 1550, 450, 1000), "#26303c", "office")
    p.room("corridor_east", "Corridor East", (3850, 1100, 450, 1450), "#26303c", "office")
    p.room("cooling_plant", "Cooling Plant", (1000, 1100, 1200, 1450), "#2a607a", "server")
    p.room("server_hall_a", "Server Hall A", (1800, 2550, 2500, 1200), "#2a4a70", "server")
    p.room("server_hall_b", "Server Hall B", (4300, 1750, 1800, 2000), "#2a4a70", "server")

    p.room("battery_room", "Battery Room", (0, 2550, 1800, 1200), "#5a4a2a", "server")

    p.door("d_recep_noc", "reception", "noc", 750)
    p.door("d_recep_tape", "reception", "tape_archive", 500)
    p.door("d_noc_corr", "noc", "corridor", 2325, 220)
    p.door("d_noc_cool", "noc", "cooling_plant", 1600)
    p.door("d_noc_break", "noc", "break_room", 350)
    p.door("d_break_corr", "break_room", "corridor", 3300)
    p.door("d_break_load", "break_room", "loading_bay", 700)
    p.door("d_load_corr", "loading_bay", "corridor_east", 1645, 190)
    p.door("d_load_sb", "loading_bay", "server_hall_b", 5500, 300, "vault")
    p.door("d_tape_cool", "tape_archive", "cooling_plant", 1950)
    p.door("d_cool_corr", "corridor_west", "cooling_plant", 2050, 240, "glass_panel")
    p.door("d_cool_sa", "cooling_plant", "server_hall_a", 2000, 240, "glass_panel")
    p.door("d_meet_corr", "meeting_room", "corridor", 3600)
    p.door("d_meet_west", "meeting_room", "corridor_west", 2300)
    p.door("d_meet_east", "meeting_room", "corridor_east", 2000)
    p.door("d_meet_sa", "meeting_room", "server_hall_a", 3000)
    p.door("d_sa_corr", "corridor_west", "server_hall_a", 2535, 200)
    p.door("d_sa_east", "corridor_east", "server_hall_a", 4075)
    p.door("d_sb_corr", "corridor_east", "server_hall_b", 2290, 300, "vault")
    p.door("d_sa_sb", "server_hall_a", "server_hall_b", 3200, 300, "vault")
    p.door("d_cool_batt", "cooling_plant", "battery_room", 1560)
    p.door("d_batt_sa", "battery_room", "server_hall_a", 3480)
    p.door("d_corr_west", "corridor", "corridor_west", 2425, 410, "none")
    p.door("d_corr_east", "corridor", "corridor_east", 1325, 410, "none")

    p.spawns(
        (500, 620), (1200, 600), (2300, 600), (2850, 1700), (2850, 2050), (2850, 620),
        (3500, 700), (700, 1880), (3600, 2350), (4550, 520), (5050, 950), (1600, 2150),
    )  # fmt: skip
    p.vents(v_noc=(1130, 1000), v_servers=(2400, 3460), v_archive=(130, 2340))

    # Reception: counter, visitors' corner, badge cabinets.
    p.desk(345, 300, kind="desk_large", screens=2)
    p.desk(527, 300, kind="desk_large", screens=1)
    p.column("cabinet", 50, 200, 3, 80)
    p.pictures(40, (200, 420, 640, 860))
    p.put("monitoring_panel", 800, 75)
    p.lounge(270, 760)
    p.row("crate", 815, 1057, 3, CRATE)
    p.put("cabinet", 950, 470)
    p.put("rug", 500, 960, w=300, h=180)
    p.many("plant_cactus", (60, 480), (60, 1030), (940, 60), (940, 570), (300, 1040), (700, 1040))

    # NOC: video wall and two rows of operators.
    p.put(
        "monitoring_panel",
        1800,
        80,
        task=("analyze_logs", "monitoring_panel"),
        repairs="lights_out",
    )
    for x in (1380, 1590, 2010, 2220):
        p.put("monitoring_panel", x, 80)
    p.bench(1500, 340, 3)
    p.bench(2060, 340, 3)
    p.bench(1500, 660, 3)
    p.desk(2060, 700, screens=3, task=("repair_deployment", "ci_console"))
    p.desk(2172, 700, screens=2)
    p.row("server_rack", 1060, 60, 3, RACK)
    p.row("server_rack", 1850, 1040, 4, RACK)
    p.row("cabinet", 1230, 1050, 3, 80)
    p.column("cabinet", 2550, 560, 3, 80)
    p.pictures(40, (2420, 2530))
    p.many("plant_cactus", (1060, 480), (2540, 1040), (2540, 170), (1060, 160))
    p.put("rug", 1800, 520, w=260, h=150)

    # Break room: counter, coffee bar, two long tables, sofas.
    p.put("fridge", 2660, 75)
    p.put("fridge", 2762, 75)
    p.put("kitchen_counter", 2972, 50)
    p.put("kitchen_sink", 3192, 50)
    p.put("kitchen_counter", 3412, 50)
    p.put("kitchen_counter", 3682, 50, w=220)
    p.row("mug", 2870, 35, 4, 65)
    p.row("mug", 3320, 35, 4, 80)
    p.put("kitchen_counter", 3150, 380, w=320)
    p.many("mug", (3050, 370), (3180, 390))
    p.put("coffee_machine", 3380, 390, task=("refill_coffee", "coffee_machine"))
    p.row("chair_stool", 3040, 450, 3, 100)
    p.dining(3780, 400)
    p.dining(2960, 850)
    p.dining(3780, 850)
    p.column("cabinet", 4252, 930, 2, 80)
    p.row("cabinet", 3832, 50, 6, 80)
    p.pictures(40, (3060, 3260, 3500))
    p.many(
        "plant_cactus",
        (4060, 1040),
        (2660, 560),
        (2660, 1040),
        (3120, 1040),
        (3480, 1040),
        (4240, 180),
        (4240, 500),
    )
    p.put("rug", 3380, 470, w=280, h=160)

    # Tape archive: shelves with narrow aisles, the terminal in the middle.
    for y in (1450, 1700, 2210):
        p.row("cabinet", 300, y, 6, 80)
    p.row("cabinet", 262, 2502, 8, 80)
    p.desk(420, 1930, kind="old_workstation", task=("calm_legacy_service", "legacy_terminal"))
    p.desk(532, 1930, kind="old_workstation", lamp=False)
    p.crates(60, 1950)
    p.crates(60, 1200)
    p.crates(870, 1200)
    p.many("crate", (957, 2507), (957, 2437), (897, 2507))
    p.pictures(1140, (270, 720))
    p.put("rug", 476, 1990, w=360, h=180)
    p.many("plant_cactus", (60, 2490), (940, 1700))
    p.put("lamp_desk", 330, 1700)

    # Loading bay: pallets in a grid, packing bench with the test devices.
    p.pallet(4800, 345)
    p.pallet(5300, 345, 2, 2)
    p.pallet(5740, 345)
    p.pallet(4800, 790, 2, 2)
    p.pallet(5740, 790)
    p.pallet(4850, 1230)
    p.pallet(5235, 1230, 2, 2)
    p.pallet(5740, 1230, 2, 2)
    p.desk(5240, 790, screens=2, task=("fix_unit_tests", "qa_terminal"))
    p.desk(5352, 790)
    p.put("rug", 5296, 850, w=380, h=180)
    p.put("monitoring_panel", 5300, 90)
    p.row("server_rack", 4520, 60, 4, RACK)
    p.row("cabinet", 5650, 50, 6, 80)
    p.column("server_rack", 6050, 1040, 4, 102)
    p.row("cabinet", 4550, 1702, 5, 80)
    p.row("crate", 4947, 1707, 4, CRATE)
    p.pictures(40, (4400, 5050, 5480))
    p.column("cabinet", 6050, 420, 3, 80)
    p.many("crate", (4343, 220), (4343, 290), (4343, 360))
    p.many("plant_cactus", (4360, 900), (4360, 1180), (6040, 940), (5860, 1690))

    # Corridors.
    p.put("rug", 2700, 1330, w=300, h=170)
    p.put("rug", 3300, 1330, w=300, h=170)
    p.put("monitoring_panel", 2900, 1160)
    p.pictures(1140, (2580, 2720, 3080, 3520, 3680))
    p.row("cabinet", 2800, 1502, 3, 80)
    p.row("chair_stool", 3150, 1500, 3, 60)
    p.many(
        "plant_cactus",
        (2250, 1150),
        (2720, 1490),
        (3060, 1490),
        (3400, 1490),
        (3800, 1490),
        (3130, 1150),
        (3800, 1150),
    )
    p.put("rug", 2425, 2050, w=200, h=340)
    p.column("cabinet", 2600, 1767, 3, 80)
    p.column("crate", 2245, 1770, 2, CRATE)
    p.column("chair_stool", 2600, 2000, 3, 60)
    p.many("plant_cactus", (2250, 1905), (2250, 2490), (2250, 2290))
    p.put("rug", 4075, 1700, w=200, h=340)
    p.put("rug", 4075, 2380, w=280, h=160)
    p.pictures(1140, (3960, 4080, 4200))
    p.column("cabinet", 4250, 1850, 3, 80)
    p.column("cabinet", 3900, 2220, 2, 80)
    p.column("chair_stool", 3900, 1500, 3, 60)
    p.many(
        "plant_cactus",
        (4250, 1150),
        (4250, 1480),
        (3900, 2490),
        (4250, 2490),
        (3900, 1800),
        (3900, 2350),
    )

    # Meeting room: table with room for the full circle.
    p.put("presentation_screen", 3230, 1625, w=300, task=("reduce_scope", "meeting_screen"))
    p.put("rug", 3230, 2090, w=560, h=300)
    p.put("meeting_table", 3230, 2090, w=360, h=120)
    for dx in (-120, 0, 120):
        p.many("chair_meeting", (3230 + dx, 2005), (3230 + dx, 2175))
        p.put("mug", 3230 + dx, 2090)
    p.many("lamp_desk", (3090, 2100), (3370, 2080))
    p.row("cabinet", 2700, 1602, 4, 80)
    p.row("cabinet", 3562, 2502, 4, 80)
    p.put("monitoring_panel", 3250, 2495)
    p.put("coffee_machine", 3780, 1770)
    p.pictures(1590, (2770, 2930, 3440))
    p.many("plant_cactus", (3790, 1610), (2710, 2490), (2710, 1760), (3790, 2230), (2710, 2110))

    # Cooling plant: units in two banks, pumps, spare parts.
    for y in (1460, 1790):
        p.row("server_rack", 1240, y, 4, RACK)
        p.row("server_rack", 1740, y, 4, RACK)
    p.row("server_rack", 1290, 2230, 6, RACK)
    p.put("monitoring_panel", 1250, 1165)
    p.put("monitoring_panel", 1930, 1165)
    p.row("cabinet", 1060, 2502, 4, 80)
    p.crates(2072, 1210)
    p.desk(1960, 2130, screens=2)
    p.column("cabinet", 2150, 2260, 2, 80)
    p.pictures(1140, (1080, 1420))
    p.put("cabinet", 1050, 2150)
    p.put("crate", 1045, 2226)

    # Battery room: rows of accumulators and the second switch for the lights.
    p.put("monitoring_panel", 620, 2630, repairs="lights_out")
    p.put("monitoring_panel", 830, 2630)
    p.put("monitoring_panel", 1050, 2630)
    p.row("server_rack", 300, 2960, 6, RACK)
    p.row("server_rack", 960, 2960, 6, RACK)
    p.row("server_rack", 300, 3240, 6, RACK)
    p.row("server_rack", 960, 3240, 6, RACK)
    p.row("server_rack", 300, 3692, 6, RACK)
    p.row("server_rack", 960, 3692, 4, RACK)
    p.column("cabinet", 1750, 2600, 4, 80)
    p.row("cabinet", 50, 2600, 4, 80)
    p.row("crate", 1570, 3707, 3, CRATE)
    p.put("crate", 1570, 3637)
    p.many("crate", (43, 3300), (43, 3370), (43, 3440))
    p.pictures(2590, (420, 500, 1180, 1300))
    p.put("chair_desk", 830, 2720)
    p.put("cabinet", 50, 3702)
    p.put("lamp_desk", 1750, 2680)

    # Server hall A: rack blocks around the release console, vent in an aisle.
    p.row("server_rack", 2160, 2960, 6, RACK)
    p.row("server_rack", 2850, 2960, 6, RACK)
    p.row("server_rack", 3520, 2960, 5, RACK)
    p.row("server_rack", 2160, 3240, 6, RACK)
    p.row("server_rack", 3520, 3240, 5, RACK)
    p.row("server_rack", 2160, 3692, 6, RACK)
    p.row("server_rack", 2850, 3692, 6, RACK)
    p.row("server_rack", 3520, 3692, 5, RACK)
    p.desk(
        3055, 3280, kind="desk_large", screens=3,
        task=("write_release_notes", "release_console"), repairs="comms_outage",
    )  # fmt: skip
    p.put("rug", 3055, 3330, w=420, h=200)
    p.put("monitoring_panel", 2680, 2620)
    p.put("monitoring_panel", 3400, 2620)
    p.row("cabinet", 3540, 2602, 4, 80)
    p.column("cabinet", 1850, 2900, 4, 80)
    p.crates(1860, 3695)
    p.crates(4180, 3695)
    p.pictures(2590, (2220, 2800, 3200, 3300))
    p.many("crate", (4255, 2840), (4255, 2910), (4255, 2980))

    # Server hall B: the big one. Two columns of blocks, reviewer in the clearing.
    for y in (2060, 2370):
        p.row("server_rack", 4660, y, 5, RACK)
        p.row("server_rack", 5340, y, 6, RACK)
    for y in (2960, 3240, 3692):
        p.row("server_rack", 4660, y, 5, RACK)
        p.row("server_rack", 5340, y, 6, RACK)
    p.desk(5480, 2680, screens=3, task=("review_pr", "git_terminal"))
    p.desk(5592, 2680, screens=2)
    p.desk(4800, 2680, screens=2)
    p.put("rug", 5536, 2740, w=380, h=180)
    p.put("monitoring_panel", 5200, 2670)
    p.row("cabinet", 4550, 1802, 5, 80)
    p.put("monitoring_panel", 5150, 1820)
    p.pictures(1790, (4420, 5010, 5290, 5820))
    p.column("cabinet", 6050, 2560, 4, 80)
    p.crates(6000, 1865)
    p.crates(4360, 3695)
    p.many("crate", (4345, 2560), (4345, 2630), (4345, 2700))
    return p


PLANS: Final = {"office_complex": office, "datacenter": datacenter}


def main() -> None:
    for map_id in sys.argv[1:] or PLANS:
        PLANS[map_id]().write()


if __name__ == "__main__":
    main()
