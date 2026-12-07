#!/usr/bin/env python3
"""Prints one field of the first element with an id in a tree of `gekko tree --json`, or its center as "x y".

usage: node-of.py <tree> <id> center|description|value|role|text|selected

A flag prints as true or false, a missing field as an empty line.
"""
import json
import sys


def find(node, wanted):
    if node.get("id") == wanted:
        return node
    for child in node.get("children", []):
        found = find(child, wanted)
        if found:
            return found
    return None


def main():
    path, wanted, field = sys.argv[1:4]
    with open(path, encoding="utf-8") as file:
        windows = json.load(file)
    node = next((found for found in (find(window, wanted) for window in windows) if found), None)
    if node is None:
        print(f"no element with the id {wanted} in {path}", file=sys.stderr)
        sys.exit(1)
    if field == "center":
        bounds = node["bounds"]
        print((bounds["left"] + bounds["right"]) // 2, (bounds["top"] + bounds["bottom"]) // 2)
    elif isinstance(node.get(field), bool):
        print("true" if node[field] else "false")
    else:
        print(node.get(field) or "")


main()
