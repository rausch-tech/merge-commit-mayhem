"""Protection of the one process that carries all rooms: message budgets, limits
per client address, and a meter that tells when the tick loop is full."""

import ipaddress
import os
import time
from dataclasses import dataclass, field
from typing import Final


def env_int(name: str, default: int) -> int:
    """A positive number from the environment, anything else is the default."""
    raw = os.environ.get(name, "").strip()
    return int(raw) if raw.isdecimal() and int(raw) > 0 else default


class TokenBucket:
    def __init__(self, rate: float, burst: float) -> None:
        self._rate = rate
        self._burst = burst
        self._tokens = burst
        self._last = time.monotonic()

    def take(self) -> float:
        """Spend one token. Returns how many seconds the caller has to wait."""
        now = time.monotonic()
        self._tokens = min(self._burst, self._tokens + (now - self._last) * self._rate) - 1.0
        self._last = now
        return max(0.0, -self._tokens / self._rate)


def address_key(host: str | None) -> str:
    """Whoever owns an IPv6 address owns its whole /64."""
    try:
        address = ipaddress.ip_address(host or "")
    except ValueError:
        return host or "unknown"
    if isinstance(address, ipaddress.IPv6Address):
        if address.ipv4_mapped is not None:
            return str(address.ipv4_mapped)
        return str(ipaddress.ip_network((address, 64), strict=False))
    return str(address)


# Lobby actions of everybody behind one address together. Each one can send a
# whole map to a whole room.
ADDRESS_ACTIONS_PER_SECOND: Final[float] = 10.0
ADDRESS_ACTION_BURST: Final[float] = 60.0


@dataclass
class Address:
    key: str
    sockets: int = 0
    actions: TokenBucket = field(
        default_factory=lambda: TokenBucket(ADDRESS_ACTIONS_PER_SECOND, ADDRESS_ACTION_BURST)
    )


class AddressBook:
    """Open sockets per client address. Forgets an address with its last one."""

    def __init__(self) -> None:
        self._by_key: dict[str, Address] = {}

    def enter(self, host: str | None) -> Address:
        key = address_key(host)
        address = self._by_key.setdefault(key, Address(key))
        address.sockets += 1
        return address

    def leave(self, address: Address) -> None:
        address.sockets -= 1
        if address.sockets <= 0 and self._by_key.get(address.key) is address:
            del self._by_key[address.key]


class LoadMeter:
    """How much of each tick the loop needs, averaged over about two seconds."""

    _WEIGHT: Final[float] = 1 / 40
    FULL: Final[float] = 0.8

    def __init__(self, tick_seconds: float) -> None:
        self._tick_seconds = tick_seconds
        self.busy_seconds = 0.0
        self.lag_seconds = 0.0

    def record(self, busy: float, interval: float) -> None:
        self.busy_seconds += (busy - self.busy_seconds) * self._WEIGHT
        lag = max(0.0, interval - self._tick_seconds)
        self.lag_seconds += (lag - self.lag_seconds) * self._WEIGHT

    @property
    def overloaded(self) -> bool:
        return self.busy_seconds > self.FULL * self._tick_seconds
