"""Recognize a small set of sensitive literal shapes without returning values.

This lexical guard complements manual review; it cannot prove a file is public.
"""

import re


_PATTERNS = {
    "oci_identifier": re.compile(r"\bocid1\.[a-z0-9]+\.[a-z0-9-]+\.[a-z0-9-]*\.[a-z0-9]{40,}\b", re.I),
    "private_key": re.compile(r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----"),
    "local_path": re.compile(r"(?:/Users/|/home/)[^/\s\"']+/[^\s\"']+"),
}


def findings(text: str) -> set[str]:
    return {name for name, pattern in _PATTERNS.items() if pattern.search(text)}
