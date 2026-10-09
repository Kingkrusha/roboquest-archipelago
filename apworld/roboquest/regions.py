from __future__ import annotations

from typing import TYPE_CHECKING

from BaseClasses import Region

from . import data

if TYPE_CHECKING:
    from .world import RoboquestWorld


def entrance_name(from_region: str, to_region: str) -> str:
    return f"{from_region} -> {to_region}"


def create_and_connect_regions(world: RoboquestWorld) -> None:
    create_all_regions(world)
    connect_regions(world)


def create_all_regions(world: RoboquestWorld) -> None:
    names = [data.BASECAMP, data.ACT_2_START, data.ACT_3_START] + [stage.name for stage in data.STAGES]
    if world.options.endless_mode:
        names.append(data.ENDLESS)
    world.multiworld.regions += [Region(name, world.player, world.multiworld) for name in names]


def all_connections(world: RoboquestWorld) -> list[tuple[str, str]]:
    """Every (from, to) pair in the region graph. Entrance rules are set in rules.py."""
    connections: list[tuple[str, str]] = [(data.BASECAMP, stage) for stage in data.ACT_ENTRY_STAGES[1]]
    hubs = {2: data.ACT_2_START, 3: data.ACT_3_START}

    for stage in data.STAGES:
        connections += [(stage.name, target) for target in stage.leads_to]
        if stage.ends_act:
            connections.append((stage.name, hubs[stage.act + 1]))

    for act, hub in hubs.items():
        connections += [(hub, stage) for stage in data.ACT_ENTRY_STAGES[act]]

    if world.options.endless_mode:
        connections.append((data.BASECAMP, data.ENDLESS))
    return connections


def connect_regions(world: RoboquestWorld) -> None:
    for from_name, to_name in all_connections(world):
        world.get_region(from_name).connect(world.get_region(to_name), entrance_name(from_name, to_name))
