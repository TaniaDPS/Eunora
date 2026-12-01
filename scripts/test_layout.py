import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class Layout(unittest.TestCase):
    def test_story_1(self):
        for name in (
            "backend/app/main.py",
            "frontend/lib/main.dart",
            ".github/workflows/backend-ci.yml",
            ".github/workflows/flutter-ci.yml",
        ):
            self.assertTrue((ROOT / name).is_file(), name)
        self.assertFalse((ROOT / "backend/.env").exists())

    def test_story_2(self):
        config = (ROOT / "frontend/lib/core/config/app_config.dart").read_text()
        self.assertIn("http://127.0.0.1:8000/api/v1", config)
        self.assertNotIn("railway.app", config)
        seed = (ROOT / "backend/scripts/demo/seed_demo_account.py").read_text(encoding="utf8")
        self.assertIn("require_local_database(", seed)

    def test_story_3(self):
        repositories = list((ROOT / "frontend/lib").rglob("demo_*_repository.dart"))
        self.assertEqual(len(repositories), 7)
        self.assertTrue(all(path.parent.name == "demo" for path in repositories))
        self.assertTrue((ROOT / "backend/scripts/demo/seed_demo_account.py").exists())

    def test_review_layout(self):
        for f in (
            "analytics/pages/analytics_page.dart",
            "analytics/pages/analytics_times_page.dart",
            "wellbeing/pages/analytics_wellbeing_page.dart",
        ):
            source = (ROOT / "frontend/lib/features" / f).read_text(encoding="utf8")
            self.assertNotIn("DemoProgressRepository", source)
            self.assertNotIn("DemoWellbeingRepository", source)
        workflow = (ROOT / ".github/workflows/backend-ci.yml").read_text()
        for script in ("test_isolation.py", "test_layout.py"):
            self.assertIn(script, workflow)
        self.assertNotIn(".env.example", (ROOT / "backend/README.md").read_text(encoding="utf8"))


if __name__ == "__main__":
    unittest.main()
