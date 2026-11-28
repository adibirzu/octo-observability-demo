from pathlib import Path

import yaml


def test_all_dependabot_updates_are_grouped_and_bounded():
    config = yaml.safe_load((Path(__file__).resolve().parents[1] / ".github/dependabot.yml").read_text())
    for update in config["updates"]:
        assert 1 <= update.get("open-pull-requests-limit", 0) <= 3, update["directory"]
        assert update.get("groups"), update["directory"]
