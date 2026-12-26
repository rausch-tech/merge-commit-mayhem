"""AI players. ``manager`` is the body and the entry point, see there for the
other modules. ``senses`` is the only place where bots learn about the world.
"""

from app.game.bots.manager import BOT_NAMES, BotManager

__all__ = ["BotManager", "BOT_NAMES"]
