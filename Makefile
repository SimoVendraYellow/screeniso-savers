.PHONY: new build check preview soak install test lint clean require-slug

SLUG ?=
NAME ?=
AUTHOR ?=
GITHUB ?=
SAVER_DIR = savers/$(SLUG)
OUTPUT_DIR = build/$(SLUG)

require-slug:
	@test -n "$(SLUG)" || { echo "error: pass SLUG=<slug>, the folder name under savers/" >&2; exit 1; }

# Creates savers/$(SLUG) from template/. AUTHOR and GITHUB default to git config user.name and the gh account.
new: require-slug
	@test -n "$(NAME)" || { echo "error: pass NAME=\"...\", the name shown in the panel" >&2; exit 1; }
	./tools/new.sh "$(SLUG)" "$(NAME)" "$(AUTHOR)" "$(GITHUB)"

# build/$(SLUG)/ScreenISO-$(SLUG).saver, signed ad-hoc.
build: require-slug
	./tools/build.sh "$(SAVER_DIR)" "$(OUTPUT_DIR)"

# saver.json, files, sources and the compiled binary against tools/policy.txt. Runs no code of the saver.
check: require-slug
	./tools/check.sh "$(SAVER_DIR)" "$(OUTPUT_DIR)"

# check, then the saver in the offscreen harness: PNGs in build/$(SLUG)/renders, video build/$(SLUG)/$(SLUG).mp4.
preview: require-slug
	./tools/preview.sh "$(SAVER_DIR)" "$(OUTPUT_DIR)"

# CPU in a window on screen for 30 seconds.
soak: require-slug
	./tools/preview.sh "$(SAVER_DIR)" "$(OUTPUT_DIR)" --no-video --soak 30

# Copies the saver to ~/Library/Screen Savers to try it on this Mac.
install: require-slug
	./tools/install.sh "$(SAVER_DIR)" "$(OUTPUT_DIR)"

# The template passes, every fixture in tests/fixtures is rejected for its reason, plus the Python unit tests.
test:
	./tools/selftest.sh

lint:
	./tools/lint.sh

clean:
	rm -rf build
