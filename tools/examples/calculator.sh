#!/bin/sh
# Print the path of a new, committed repository for the getting-started guide.
set -eu

repo=$(mktemp -d "${TMPDIR:-/tmp}/shoestring-calculator.XXXXXX")
cd "$repo"
git init --quiet -b main
mkdir test
cat > calc.py <<'PY'
def add(a, b):
    """Return a + b."""
    raise NotImplementedError
PY
touch test/__init__.py
cat > test/test_calc.py <<'PY'
import unittest

from calc import add


class AddTest(unittest.TestCase):
    def test_small(self):
        self.assertEqual(add(2, 3), 5)

    def test_negative(self):
        self.assertEqual(add(-4, 1), -3)
PY
git add -- calc.py test/__init__.py test/test_calc.py
git -c user.name=Example -c user.email=example@example.invalid -c commit.gpgsign=false \
    commit --quiet -m "Add calculator with two failing tests"
pwd -P
