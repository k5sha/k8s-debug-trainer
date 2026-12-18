import argparse
import random
import sys

from base import load_state, save_state
from scenarios import ALL_SCENARIOS

sys.stdout.reconfigure(encoding="utf-8")

REGISTRY = {s.id: s for s in ALL_SCENARIOS}


def cmd_list(_args):
    for s in REGISTRY.values():
        print(f"{s.id:20} {s.title}")


def cmd_inject(args):
    scenario = REGISTRY.get(args.id)
    if scenario is None:
        sys.exit(f"Unknown scenario: {args.id}")
    state = load_state()
    if args.id in state["active"]:
        sys.exit(f"Scenario {args.id} is already active")
    snapshot = scenario.inject()
    state["active"][args.id] = snapshot
    save_state(state)
    print(f"Injected: {args.id}")


def cmd_random(_args):
    state = load_state()
    candidates = [s for s in REGISTRY.values() if s.id not in state["active"]]
    if not candidates:
        sys.exit("All scenarios are already active. Run reset first.")
    scenario = random.choice(candidates)
    state["active"][scenario.id] = scenario.inject()
    save_state(state)
    print("Injected a random scenario. Find what is broken.")


def cmd_reset(args):
    state = load_state()
    ids = list(state["active"]) if args.id in (None, "all") else [args.id]
    for sid in ids:
        if sid not in state["active"]:
            print(f"{sid} is not active, skipping")
            continue
        REGISTRY[sid].revert(state["active"][sid])
        del state["active"][sid]
        print(f"Reverted: {sid}")
    save_state(state)


def cmd_status(_args):
    state = load_state()
    if not state["active"]:
        print("No active scenarios")
    for sid in state["active"]:
        print(f"ACTIVE: {sid}")


def cmd_answer(_args):
    state = load_state()
    if not state["active"]:
        print("No active scenarios")
    for sid in state["active"]:
        print(f"{sid}: {REGISTRY[sid].hint}")


def main():
    parser = argparse.ArgumentParser(description="Chaos tool for retail-store")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("list", help="List scenarios without answers").set_defaults(func=cmd_list)
    p = sub.add_parser("inject", help="Break a specific scenario")
    p.add_argument("id")
    p.set_defaults(func=cmd_inject)
    sub.add_parser("random", help="Break a random scenario").set_defaults(func=cmd_random)
    p = sub.add_parser("reset", help="Revert a scenario (or all)")
    p.add_argument("id", nargs="?", default="all")
    p.set_defaults(func=cmd_reset)
    sub.add_parser("status", help="Show active scenarios").set_defaults(func=cmd_status)
    sub.add_parser("answer", help="Hint for active scenarios (if stuck)").set_defaults(func=cmd_answer)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
