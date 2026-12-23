.PHONY: release

release:
	@test -n "$(V)" || (echo "Usage: make release V=0.2.0" && exit 1)
	@git diff --quiet && git diff --cached --quiet || (echo "Working tree has uncommitted changes; commit or stash first." && exit 1)
	@git rev-parse --verify -q "refs/tags/v$(V)" >/dev/null && (echo "Tag v$(V) already exists." && exit 1) || true
	python3 -c 'import pathlib, re; p=pathlib.Path("charts/minecraft-server/Chart.yaml"); p.write_text(re.sub(r"^version:\s*.*$$", "version: $(V)", p.read_text(), count=1, flags=re.M))'
	git add charts/minecraft-server/Chart.yaml
	git commit -m "chore(chart): release v$(V)"
	git tag "v$(V)"
	git push origin main "v$(V)"
