"""The website address must be the same everywhere, or the one-line installers return 404."""

from __future__ import annotations

import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def site_base() -> str:
    match = re.search(r'ASTRO_BASE \|\| "(/[^"]+)"', read("site/astro.config.mjs"))
    assert match
    return match[1]


@pytest.mark.parametrize(
    "path",
    [
        "README.md",
        "docs/INSTALLATION.md",
        "site/public/install.ps1",
        "site/public/install.sh",
        "site/src/pages/index.astro",
    ],
)
def test_addresses_match_the_site_base(path: str) -> None:
    text = read(path)
    pages = set(re.findall(r"axcel-blade\.github\.io(/[\w-]+)", text))
    repositories = set(re.findall(r"github\.com/axcel-blade(/[\w-]+)", text))
    assert pages == {site_base()}
    assert "/UE-MCP" not in repositories  # the name before the repository was renamed
