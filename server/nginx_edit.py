"""Small, careful edits of nginx site files for the WebSocket access.

Used by deploy/install_nkc_api.sh on the VPS:

    python3 nginx_edit.py add-include <file> <domain> <include path>
    python3 nginx_edit.py move-port80 <file>...

Each command rewrites a file only when something changes, and prints what it
did. Anything it does not fully understand stops it with an error and leaves
the file untouched: the caller then restores its backups.
"""
from __future__ import annotations

import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

# Same port on every address: certbot's temporary blocks listen on "8080" too, and nginx
# would not match them to connections made to a specific address.
INTERNAL_HTTP = "8080"
_PORT80_IPV4 = {"80", "0.0.0.0:80", "*:80"}
_PORT80_IPV6 = {"[::]:80"}


class NginxEditError(ValueError):
    pass


@dataclass
class Directive:
    name: str
    args: list[str]
    start: int  # offset of the directive name
    end: int  # offset just after its ';'


@dataclass
class ServerBlock:
    start: int
    end: int  # offset just after the closing '}'
    directives: list[Directive] = field(default_factory=list)

    def values(self, name: str) -> list[list[str]]:
        return [d.args for d in self.directives if d.name == name]

    @property
    def names(self) -> set[str]:
        return {name for args in self.values("server_name") for name in args}

    @property
    def tls(self) -> bool:
        return any("ssl" in args[1:] or args[0].endswith("443") for args in self.values("listen"))


def _tokens(text: str):
    """Yields (kind, value, start, end): kind is 'word', '{', '}' or ';'. Comments are skipped."""
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c.isspace():
            i += 1
        elif c == "#":
            while i < n and text[i] != "\n":
                i += 1
        elif c in "{};":
            yield c, c, i, i + 1
            i += 1
        else:
            start = i
            value = []
            while i < n and not text[i].isspace() and text[i] not in "{};#":
                if text[i] in "\"'":
                    quote = text[i]
                    i += 1
                    while i < n and text[i] != quote:
                        if text[i] == "\\":
                            i += 1
                        value.append(text[i])
                        i += 1
                    if i >= n:
                        raise NginxEditError("guillemet non fermé")
                    i += 1
                else:
                    value.append(text[i])
                    i += 1
            yield "word", "".join(value), start, i


def server_blocks(text: str) -> list[ServerBlock]:
    """Server blocks of a file, with the directives written directly in them."""
    blocks: list[ServerBlock] = []
    stack: list[tuple[str, ServerBlock | None]] = []
    words: list[tuple[str, int]] = []
    for kind, value, start, end in _tokens(text):
        if kind == "word":
            words.append((value, start))
        elif kind == "{":
            name = words[0][0] if words else ""
            block = ServerBlock(start=words[0][1] if words else start, end=-1) if name == "server" else None
            stack.append((name, block))
            words = []
        elif kind == ";":
            if words and stack and stack[-1][1] is not None:
                stack[-1][1].directives.append(
                    Directive(words[0][0], [w for w, _ in words[1:]], words[0][1], end)
                )
            words = []
        else:  # "}"
            if not stack:
                raise NginxEditError("accolade fermante en trop")
            _, block = stack.pop()
            if block is not None:
                block.end = end
                blocks.append(block)
            words = []
    if stack:
        raise NginxEditError("accolade ouvrante non fermée")
    return sorted(blocks, key=lambda b: b.start)


def add_include(text: str, domain: str, include: str) -> tuple[str, bool]:
    """Adds `include <include>;` to the HTTPS server block of <domain>, once."""
    targets = [b for b in server_blocks(text) if domain in b.names and b.tls]
    if len(targets) != 1:
        raise NginxEditError(f"{len(targets)} bloc(s) HTTPS pour {domain} : un seul attendu")
    block = targets[0]
    if [include] in block.values("include"):
        return text, False
    anchor = next(d for d in block.directives if d.name == "server_name")
    line_start = text.rfind("\n", 0, anchor.start) + 1
    indent = re.match(r"[ \t]*", text[line_start:]).group(0) or "    "
    line_end = text.find("\n", anchor.end)
    line_end = len(text) if line_end < 0 else line_end
    addition = f"\n{indent}include {include}; # NKC VPN : accès WebSocket"
    return text[:line_end] + addition + text[line_end:], True


def move_port80(text: str) -> tuple[str, int]:
    """Moves every `listen 80` of the file to INTERNAL_HTTP; nginx's stream module takes port 80."""
    edits: list[tuple[int, int, str]] = []
    for block in server_blocks(text):
        for directive in block.directives:
            if directive.name != "listen" or not directive.args:
                continue
            address, options = directive.args[0], directive.args[1:]
            if address in _PORT80_IPV4:
                if "ssl" in options or "proxy_protocol" in options:
                    raise NginxEditError(f"listen {address} avec options {options} : non géré")
                edits.append((directive.start, directive.end, "listen " + " ".join([INTERNAL_HTTP, *options]) + ";"))
            elif address in _PORT80_IPV6:
                edits.append((directive.start, directive.end, "# listen [::]:80 retiré (port 80 servi par stream)"))
            elif re.fullmatch(r".*:80", address):
                raise NginxEditError(f"listen {address} : adresse précise sur le port 80, non gérée")
    for start, end, replacement in sorted(edits, reverse=True):
        text = text[:start] + replacement + text[end:]
    return text, len(edits)


def main(argv: list[str]) -> int:
    try:
        if len(argv) == 4 and argv[0] == "add-include":
            path = Path(argv[1])
            text, changed = add_include(path.read_text(encoding="utf-8"), argv[2], argv[3])
            if changed:
                path.write_text(text, encoding="utf-8")
            print("include ajouté" if changed else "include déjà présent")
            return 0
        if len(argv) >= 2 and argv[0] == "move-port80":
            new_texts = {}
            for name in argv[1:]:
                path = Path(name)
                new_texts[path] = move_port80(path.read_text(encoding="utf-8"))
            for path, (text, count) in new_texts.items():
                if count:
                    path.write_text(text, encoding="utf-8")
                print(f"{path}: {count} listen 80 déplacé(s) vers {INTERNAL_HTTP}")
            return 0
    except (NginxEditError, OSError) as exc:
        print(f"ARRET : {exc}", file=sys.stderr)
        return 1
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
