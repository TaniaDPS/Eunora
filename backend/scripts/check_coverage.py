import json
import sys
from pathlib import Path

MIN_LINE_COVERAGE = 65.0
MIN_BRANCH_COVERAGE = 50.0


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: python scripts/check_coverage.py coverage.json")
        return 2

    path = Path(sys.argv[1])
    if not path.is_file():
        print(f"Coverage report not found: {path}")
        return 2

    payload = json.loads(path.read_text(encoding="utf-8"))
    totals = payload["totals"]

    covered_lines = totals["covered_lines"]
    total_lines = totals["num_statements"]
    covered_branches = totals["covered_branches"]
    total_branches = totals["num_branches"]

    if total_lines <= 0 or total_branches <= 0:
        print("Coverage must include executable lines and branches.")
        return 1

    line_coverage = 100 * covered_lines / total_lines
    branch_coverage = 100 * covered_branches / total_branches

    print(f"Line coverage:   {line_coverage:.2f}%")
    print(f"Branch coverage: {branch_coverage:.2f}%")
    print(f"Required lines:  {MIN_LINE_COVERAGE:.2f}%")
    print(f"Required branches: {MIN_BRANCH_COVERAGE:.2f}%")

    if line_coverage < MIN_LINE_COVERAGE:
        print("FAILED: insufficient line coverage")
        return 1

    if branch_coverage < MIN_BRANCH_COVERAGE:
        print("FAILED: insufficient branch coverage")
        return 1

    print("Coverage requirements passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
