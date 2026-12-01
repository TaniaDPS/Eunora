import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from scripts.local_database import require_local_database


class Isolation(unittest.TestCase):
    def test_rejections_before_docker(self):
        for host, db, marker, override in [
            ("other.invalid", "eunora_refactor_test", "a" * 64, ""),
            ("127.0.0.1", "team_test", "a" * 64, ""),
            ("127.0.0.1", "eunora_refactor_test", "", ""),
            ("127.0.0.1", "eunora_refactor_test", "a" * 64, "invalid-sentinel"),
        ]:
            with self.subTest(host=host, db=db, marker=marker, override=override):
                with patch("subprocess.check_output") as inspect, self.assertRaises(ValueError):
                    require_local_database(host, 12345, db, marker, override)
                inspect.assert_not_called()

    def test_libpq_routing_overrides(self):
        for key in ("PGHOSTADDR", "PGSERVICE", "PGSERVICEFILE"):
            with self.subTest(key=key), patch.dict("os.environ", {key: "invalid-sentinel"}):
                with patch("subprocess.check_output") as inspect, self.assertRaises(ValueError):
                    require_local_database("127.0.0.1", 12345, "eunora_refactor_test", "a" * 64, "")
                inspect.assert_not_called()

    def test_inspected_container(self):
        for metadata in (
            "postgres:16-alpine true {}",
            "postgres:16-alpine false {}",
            'other true {"/var/lib/postgresql/data":""}',
        ):
            with (
                self.subTest(metadata=metadata),
                patch("subprocess.check_output", side_effect=["127.0.0.1:12345", metadata]),
                self.assertRaises(ValueError),
            ):
                require_local_database("127.0.0.1", 12345, "eunora_refactor_test", "a" * 64, "")

    def test_wrong_port(self):
        with patch("subprocess.check_output", return_value="127.0.0.1:32199") as inspect:
            with self.assertRaises(ValueError):
                require_local_database("127.0.0.1", 12345, "eunora_refactor_test", "a" * 64, "")
            self.assertTrue(inspect.called)


if __name__ == "__main__":
    unittest.main()
