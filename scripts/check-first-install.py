"""Run the publication transaction on temporary files without a login service."""
from pathlib import Path
import runpy
import signal
import tempfile

module = runpy.run_path(str(Path(__file__).with_name("publish-install.py")))
publish = module["publish"]
signal.signal(signal.SIGTERM, module["interrupted"])
for failure in ("load", "signal", "existing-app", "existing-agent", "normal", "registered"):
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        stage = root / "stage"
        stage.mkdir()
        (stage / "BetterOptions.app").mkdir()
        (stage / "agent.plist").write_text("new")
        app, agent = root / "app", root / "agent"
        if failure == "existing-app":
            app.mkdir()
            (app / "old").touch()
        if failure == "existing-agent":
            agent.write_text("old")

        loaded = []

        def register(path):
            assert app.is_dir() and path.read_text() == "new"
            if failure == "load":
                raise RuntimeError("registration refused")
            if failure == "signal":
                raise SystemExit(143)
            loaded.append(path)
            if failure == "registered":
                signal.raise_signal(signal.SIGTERM)

        try:
            publish(stage, app, agent, register)
        except (FileExistsError, RuntimeError, SystemExit) as error:
            expected = {"load": RuntimeError, "signal": SystemExit,
                        "existing-app": FileExistsError, "existing-agent": FileExistsError}
            assert isinstance(error, expected[failure])
            assert (stage / "BetterOptions.app").is_dir()
            assert (stage / "agent.plist").read_text() == "new"
            assert app.exists() == (failure == "existing-app")
            assert agent.exists() == (failure == "existing-agent")
            if app.exists():
                assert (app / "old").exists()
            if agent.exists():
                assert agent.read_text() == "old"
            if failure in ("load", "signal"):
                publish(stage, app, agent, lambda path: None)
                assert app.is_dir() and agent.is_file()
        else:
            assert failure in ("normal", "registered") and loaded == [agent]
            assert app.is_dir() and agent.is_file()
print("First install, rollback, retry and destination conflicts passed")
