"""Phone access on home Wi-Fi (A1 item 2).

The server may listen on:
- a loopback address (127.x.x.x, ::1, localhost): always;
- a private home-network address (192.168.x.x, 10.x.x.x, 172.16-31.x.x): only with
  APP_ENV=dev (backend/tool/run_lan.sh);
- anything else (0.0.0.0, a public address): never.

How the address is found: run_lan.sh sets GEOPOST_BIND_HOST to the address it passes
to uvicorn. Without it, the `--host` value on the uvicorn command line is used, so a
hand-typed `uvicorn ... --host 0.0.0.0` is caught too. Without either, uvicorn's
default (127.0.0.1) applies.
"""

import ipaddress
import os
import sys

BIND_HOST_ENV = "GEOPOST_BIND_HOST"
DEFAULT_HOST = "127.0.0.1"

_PRIVATE = [ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")]


class BindHostError(RuntimeError):
    """The server refuses to start on this address. The message is safe to print."""


def _ipv4(value: str) -> ipaddress.IPv4Address | None:
    try:
        addr = ipaddress.ip_address(value.strip())
    except ValueError:
        return None
    return addr if isinstance(addr, ipaddress.IPv4Address) else None


def is_private_lan(value: str | None) -> bool:
    """True only for a home-network IPv4 address (not loopback, not 0.0.0.0)."""
    addr = _ipv4(value or "")
    return addr is not None and any(addr in net for net in _PRIVATE)


def is_loopback(value: str) -> bool:
    if value.strip().lower() == "localhost":
        return True
    try:
        return ipaddress.ip_address(value.strip()).is_loopback
    except ValueError:
        return False


def host_from_argv(argv: list[str]) -> str | None:
    """The value of `--host X` or `--host=X`, if any (last one wins, as in uvicorn)."""
    host = None
    for i, arg in enumerate(argv):
        if arg == "--host" and i + 1 < len(argv):
            host = argv[i + 1]
        elif arg.startswith("--host="):
            host = arg.split("=", 1)[1]
    return host


def bind_host(environ=None, argv: list[str] | None = None) -> str:
    environ = os.environ if environ is None else environ
    argv = sys.argv if argv is None else argv
    return environ.get(BIND_HOST_ENV) or host_from_argv(argv) or DEFAULT_HOST


def check_bind_host(host: str, app_env: str) -> None:
    if is_loopback(host):
        return
    if is_private_lan(host):
        if app_env == "dev":
            return
        raise BindHostError(
            "The server may listen on a home Wi-Fi address only with APP_ENV=dev. "
            "Use --host 127.0.0.1."
        )
    raise BindHostError(
        "The server listens only on 127.0.0.1, or on a private home Wi-Fi address "
        "with APP_ENV=dev (backend/tool/run_lan.sh). Not on this address."
    )
