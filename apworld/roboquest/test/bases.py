from test.bases import WorldTestBase

from ..world import RoboquestWorld


class RoboquestTestBase(WorldTestBase):
    game = "Roboquest"
    world: RoboquestWorld
