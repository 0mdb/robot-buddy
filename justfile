# Robot Buddy — Task Runner
# Usage: just <recipe>        List all: just --list

set dotenv-load := false
project := justfile_directory()

# ── Testing ──────────────────────────────────────────────

# Run all tests
test-all: test-supervisor test-server test-dashboard

# Host-side unit tests for pure face firmware logic (gesture classifier, SPSC queue)
test-face-host:
    cd {{project}}/esp32-face && mkdir -p build-host && g++ -std=c++17 -O1 -Wall -Wextra -Werror -fsanitize=address,undefined -pthread -Imain test/test_host.cpp main/touch_gesture.cpp -o build-host/test_host && ./build-host/test_host

# Host-side render test: real face_ui.cpp drawing vs a full-clear reference (dirty-rect correctness)
test-face-render:
    cd {{project}}/esp32-face && mkdir -p build-host && g++ -std=c++17 -O1 -w -fsanitize=address,undefined -Itest/stubs -Imain test/render_harness.cpp main/face_state.cpp main/conv_border.cpp main/system_face.cpp main/touch_gesture.cpp -o build-host/render_harness && ./build-host/render_harness

# Run supervisor tests (with optional filter)
test-supervisor *filter:
    cd {{project}}/supervisor && uv run pytest tests/ -v {{filter}}

# Run server tests (with optional filter)
test-server *filter:
    cd {{project}}/server && uv run pytest tests/ -v {{filter}}

# Run dashboard tests
test-dashboard *filter:
    cd {{project}}/dashboard && npx vitest run --passWithNoTests {{filter}}

# ── Linting ──────────────────────────────────────────────

# Run all lint checks (no auto-fix)
lint: lint-python lint-cpp lint-dashboard

# Run all lint checks and auto-fix
lint-fix: lint-python-fix lint-cpp-fix lint-dashboard-fix

# Check Python formatting + lint
lint-python:
    cd {{project}}/supervisor && uv run ruff format --check {{project}}/server/ {{project}}/supervisor/
    cd {{project}}/supervisor && uv run ruff check {{project}}/server/ {{project}}/supervisor/

# Auto-fix Python formatting + lint
lint-python-fix:
    cd {{project}}/supervisor && uv run ruff format {{project}}/server/ {{project}}/supervisor/
    cd {{project}}/supervisor && uv run ruff check --fix {{project}}/server/ {{project}}/supervisor/

# Check C++ formatting + static analysis
lint-cpp:
    clang-format --dry-run -Werror {{project}}/esp32-reflex/main/*.cpp {{project}}/esp32-reflex/main/*.h {{project}}/esp32-face/main/*.cpp {{project}}/esp32-face/main/*.h
    cppcheck --language=c++ --enable=warning,performance,portability --suppress=missingIncludeSystem --error-exitcode=1 -I {{project}}/esp32-reflex/main {{project}}/esp32-reflex/main/*.cpp {{project}}/esp32-reflex/main/*.h
    cppcheck --language=c++ --enable=warning,performance,portability --suppress=missingIncludeSystem --error-exitcode=1 -I {{project}}/esp32-face/main {{project}}/esp32-face/main/*.cpp {{project}}/esp32-face/main/*.h

# Auto-fix C++ formatting
lint-cpp-fix:
    clang-format -i {{project}}/esp32-reflex/main/*.cpp {{project}}/esp32-reflex/main/*.h {{project}}/esp32-face/main/*.cpp {{project}}/esp32-face/main/*.h

# Run clang-tidy deep static analysis on firmware (requires: just build-reflex, just build-face)
# Uses esp-clang (Xtensa-capable clang) — install: python3 ~/esp/esp-idf/tools/idf_tools.py install esp-clang
_ESP_CLANG_TIDY := "/home/ben/.espressif/tools/esp-clang/esp-18.1.2_20240912/esp-clang/bin/clang-tidy"
lint-cpp-tidy:
    {{_ESP_CLANG_TIDY}} -p {{project}}/esp32-reflex/build \
        {{project}}/esp32-reflex/main/*.cpp
    {{_ESP_CLANG_TIDY}} -p {{project}}/esp32-face/build \
        {{project}}/esp32-face/main/*.cpp

# Check dashboard formatting + lint
lint-dashboard:
    cd {{project}}/dashboard && npx biome check src/
    cd {{project}}/dashboard && npx tsc -b --noEmit

# Auto-fix dashboard formatting + lint
lint-dashboard-fix:
    cd {{project}}/dashboard && npx biome check --fix src/

# ── Running ──────────────────────────────────────────────

# Run supervisor with mock hardware (no robot needed)
run-mock *args:
    cd {{project}}/supervisor && uv run python -m supervisor --mock --no-face --no-vision {{args}}

# Run supervisor (default ports)
run *args:
    cd {{project}}/supervisor && uv run python -m supervisor {{args}}

# Run planner server
# Install/refresh the dev-box user services (Ollama :11435 + server :8100) and start them.
devbox-services:
    mkdir -p ~/.config/systemd/user
    cp deploy/devbox/buddy-ollama.service deploy/devbox/buddy-server.service ~/.config/systemd/user/
    systemctl --user daemon-reload
    systemctl --user enable --now buddy-ollama.service buddy-server.service
    systemctl --user --no-pager status buddy-ollama.service buddy-server.service | grep -E "Active|●"

# ── Jarvis (owner assistant, jarvis/README.md) ─────────────

# Run Jarvis in the foreground (env: ~/.config/jarvis/jarvis.env)
jarvis-run:
    cd {{project}}/jarvis && uv run python -m jarvis

# Ask Jarvis from the terminal; no args opens a prompt
jarvis *text:
    cd {{project}}/jarvis && uv run python -m jarvis.cli "{{text}}"

# Run Jarvis tests
jarvis-test *filter:
    cd {{project}}/jarvis && uv run --extra dev pytest tests/ -v {{filter}}

# Install + start the Jarvis systemd user service (reads the main checkout)
jarvis-service:
    cd {{project}}/jarvis && uv sync
    mkdir -p ~/.config/systemd/user
    cp jarvis/deploy/jarvis-server.service ~/.config/systemd/user/
    systemctl --user daemon-reload
    systemctl --user enable --now jarvis-server.service
    systemctl --user --no-pager status jarvis-server.service | grep -E "Active|●"

run-server:
    bash -lc 'set -a; [ -f "{{project}}/.env" ] && source "{{project}}/.env"; set +a; cd "{{project}}/server" && uv run python -m app.main'

# Over-the-air rig: speak to the real robot from a speaker by this box, score what it did.
# `just air --device plughw:CARD=Audio,DEV=0 wake` | `eou` | `talk --script twenty_questions [--kid claude --judge]`
# (--kid claude / --judge need ANTHROPIC_API_KEY). Reports land in server/eval_out/air/<run>/.
air *args:
    bash -lc 'set -a; [ -f "{{project}}/.env" ] && source "{{project}}/.env"; set +a; cd "{{project}}/server" && .venv/bin/python -m app.eval.air {{args}}'

# Run BFCL-style tool-selection eval against the running planner server.
# Extra args pass through (e.g. `just eval-tools --threshold 0.9 --host http://...`).
eval-tools *args:
    cd {{project}}/server && .venv/bin/python -m app.eval {{args}}

# Run dashboard dev server
run-dashboard:
    cd {{project}}/dashboard && npx vite

# Build dashboard (outputs to supervisor/static/)
build-dashboard:
    cd {{project}}/dashboard && npm run build

# Run face simulator V3
sim:
    cd {{project}} && uv run --project tools --extra sim python -m tools.face_sim_v3

# Run a tool script (e.g. just tool serial_diag --all)
tool script *args:
    uv run --project {{project}}/tools python {{project}}/tools/{{script}}.py {{args}}

# Run serial diagnostics on connected MCUs
serial-diag *args:
    uv run --project {{project}}/tools python {{project}}/tools/serial_diag.py {{args}}

# ── ESP32 Firmware ───────────────────────────────────────

# ESP-IDF export script (used if `idf.py` isn't already on PATH)
# Override if your ESP-IDF lives elsewhere: `ESP_IDF_EXPORT=/path/to/esp-idf/export.sh just build-reflex`
ESP_IDF_EXPORT := env_var_or_default("ESP_IDF_EXPORT", "$HOME/esp/esp-idf/export.sh")
ESP_IDF_EXPORT_LOG := env_var_or_default("ESP_IDF_EXPORT_LOG", "/tmp/idf_export.log")

# Build reflex firmware (also filters GCC-specific flags from compile_commands.json for clang/clang-tidy)
build-reflex:
    @expected="{{project}}/esp32-reflex"; \
        cache="{{project}}/esp32-reflex/build/CMakeCache.txt"; \
        if [ -f "$cache" ]; then \
            configured=$(grep -m1 '^CMAKE_HOME_DIRECTORY:INTERNAL=' "$cache" | cut -d= -f2-); \
            if [ -n "$configured" ] && [ "$configured" != "$expected" ]; then \
                echo "Build dir mismatch (configured for $configured, expected $expected). Running idf.py fullclean..."; \
                if command -v idf.py >/dev/null 2>&1; then \
                    cd "$expected" && idf.py fullclean; \
                else \
                    if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
                        echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
                        echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
                        exit 1; \
                    fi; \
                    bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-reflex" && idf.py fullclean'; \
                fi; \
            fi; \
        fi
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-reflex && idf.py build; \
    else \
        if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
            echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
            echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
            exit 1; \
        fi; \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-reflex" && idf.py build'; \
    fi
    python3 {{project}}/tools/gen_clang_db.py \
        {{project}}/esp32-reflex/build/compile_commands.json \
        {{project}}/esp32-reflex/build/compile_commands.json

# ---- STM32G431 reflex (~/mcu-core boards/buddy-reflex, replaces esp32-reflex on the v3 board) ----
MCU_CORE := env_var_or_default("MCU_CORE", "$HOME/mcu-core")

# Host tests of the hardware-free reflex logic (protocol v2, control, safety, IMU conversion)
test-reflex-core:
    cd {{MCU_CORE}} && cargo test -p mcu-link -p lsm6dsv16x -p buddy-reflex-core

# Build the v3 board firmware and a .bin for the Pi-side UART flash (deploy/flash_reflex_g431.sh)
build-reflex-g431:
    cd {{MCU_CORE}}/boards/buddy-reflex && cargo build --release --no-default-features --features board-v3 --target-dir {{MCU_CORE}}/target/v3
    llvm-objcopy -O binary {{MCU_CORE}}/target/v3/thumbv7em-none-eabihf/release/buddy-reflex {{MCU_CORE}}/target/v3/buddy-reflex.bin
    @ls -l {{MCU_CORE}}/target/v3/buddy-reflex.bin

# Run on the NUCLEO-G431RB bench over SWD (no IMU attached), RTT log in the terminal
bench-reflex-g431:
    cd {{MCU_CORE}}/boards/buddy-reflex && cargo run --release --features no-imu-fault

# Build face firmware (also filters GCC-specific flags from compile_commands.json for clang/clang-tidy)
build-face:
    @expected="{{project}}/esp32-face"; \
        cache="{{project}}/esp32-face/build/CMakeCache.txt"; \
        if [ -f "$cache" ]; then \
            configured=$(grep -m1 '^CMAKE_HOME_DIRECTORY:INTERNAL=' "$cache" | cut -d= -f2-); \
            if [ -n "$configured" ] && [ "$configured" != "$expected" ]; then \
                echo "Build dir mismatch (configured for $configured, expected $expected). Running idf.py fullclean..."; \
                if command -v idf.py >/dev/null 2>&1; then \
                    cd "$expected" && idf.py fullclean; \
                else \
                    if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
                        echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
                        echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
                        exit 1; \
                    fi; \
                    bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-face" && idf.py fullclean'; \
                fi; \
            fi; \
        fi
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-face && idf.py build; \
    else \
        if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
            echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
            echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
            exit 1; \
        fi; \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-face" && idf.py build'; \
    fi
    python3 {{project}}/tools/gen_clang_db.py \
        {{project}}/esp32-face/build/compile_commands.json \
        {{project}}/esp32-face/build/compile_commands.json

# Flash reflex firmware
flash-reflex: build-reflex
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-reflex && idf.py flash; \
    else \
        if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
            echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
            echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
            exit 1; \
        fi; \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-reflex" && idf.py flash'; \
    fi

_REFLEX_UART_IDF := "idf.py -B build-uart -D SDKCONFIG=build-uart/sdkconfig -D SDKCONFIG_DEFAULTS=\"sdkconfig.defaults;sdkconfig.uart\""

# Build reflex firmware for the J9 UART link (build-uart/)
build-reflex-uart:
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-reflex && {{_REFLEX_UART_IDF}} build; \
    else \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-reflex" && {{_REFLEX_UART_IDF}} build'; \
    fi

# Flash the J9 UART reflex firmware over USB-C, with J9 fully unplugged (manual only)
flash-reflex-uart: build-reflex-uart
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-reflex && {{_REFLEX_UART_IDF}} flash; \
    else \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-reflex" && {{_REFLEX_UART_IDF}} flash'; \
    fi

# Flash face firmware
flash-face: build-face
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-face && idf.py flash; \
    else \
        if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
            echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
            echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
            exit 1; \
        fi; \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-face" && idf.py flash'; \
    fi

# Face firmware, P2 UART link (docs/face-uart-transport.md). Own build dir + sdkconfig,
# so the USB build in build/ is untouched. Flash over the face's USB-C as usual.
_FACE_UART_IDF := "idf.py -B build-uart -D SDKCONFIG=build-uart/sdkconfig -D SDKCONFIG_DEFAULTS=\"sdkconfig.defaults;sdkconfig.uart\""

# Build face firmware for the P2 UART link (build-uart/)
build-face-uart:
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-face && {{_FACE_UART_IDF}} build; \
    else \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-face" && {{_FACE_UART_IDF}} build'; \
    fi

# Flash the P2 UART face firmware over the face USB-C (manual only)
flash-face-uart: build-face-uart
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-face && {{_FACE_UART_IDF}} flash; \
    else \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-face" && {{_FACE_UART_IDF}} flash'; \
    fi

# Monitor reflex serial output
monitor-reflex:
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-reflex && idf.py monitor; \
    else \
        if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
            echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
            echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
            exit 1; \
        fi; \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-reflex" && idf.py monitor'; \
    fi

# Monitor face serial output
monitor-face:
    @if command -v idf.py >/dev/null 2>&1; then \
        cd {{project}}/esp32-face && idf.py monitor; \
    else \
        if [ ! -f "{{ESP_IDF_EXPORT}}" ]; then \
            echo "ESP-IDF export script not found: {{ESP_IDF_EXPORT}}"; \
            echo "Install ESP-IDF or set ESP_IDF_EXPORT=/path/to/export.sh"; \
            exit 1; \
        fi; \
        bash -lc 'source "{{ESP_IDF_EXPORT}}" >"{{ESP_IDF_EXPORT_LOG}}" 2>&1 && cd "{{project}}/esp32-face" && idf.py monitor'; \
    fi

# ── Deployment ───────────────────────────────────────────

# Deploy supervisor (update)
deploy:
    cd {{project}} && bash deploy/update.sh

# First-time install on Pi
install:
    cd {{project}} && bash deploy/install.sh

# ── Wake Word Training ─────────────────────────────────────

# Setup training environment (run once)
setup-training:
    cd {{project}}/training && bash setup.sh

# Train "Hey Buddy" wake word model
train-wakeword *phase:
    cd {{project}}/training && bash train.sh {{phase}}

# Retrain wake word model (augment + train only, skip clip generation)
retrain-wakeword:
    cd {{project}}/training && bash train.sh augment && bash train.sh train

# Deploy trained model to supervisor
deploy-wakeword:
    cp {{project}}/training/output/hey_buddy.onnx {{project}}/supervisor/models/hey_buddy.onnx
    @echo "Deployed hey_buddy.onnx to supervisor/models/"

# Download built-in openWakeWord models for testing (alexa, hey_jarvis, hey_mycroft)
download-wakewords:
    cd {{project}}/supervisor && uv run python -c "from openwakeword.utils import download_models; download_models(['alexa', 'hey_jarvis', 'hey_mycroft'])"
    @echo "Built-in models downloaded. Use: just run --wakeword-model alexa"

# ── MCU Benchmark ───────────────────────────────────────

# Run MCU benchmark harness (e.g. just mcu-benchmark --target face --base-url http://192.168.55.25:8080)
mcu-benchmark *args:
    cd {{project}}/supervisor && uv run python -m supervisor.api.mcu_benchmark {{args}}

# ── Parity ──────────────────────────────────────────────

# Check V3 sim / MCU face parity
check-parity:
    cd {{project}} && uv run --project tools python tools/check_face_parity.py

# ── Vantage manifest ─────────────────────────────────────

# Emit Buddy's Vantage capability manifest from this repo's real config.
# Vantage consumes this — never hand-edit a manifest over there.
emit-manifest *args:
    cd {{project}} && PYTHONPATH=. uv run --project supervisor python tools/emit_manifest.py {{args}}

# Fail if ~/vantage's checked-in manifest no longer matches this repo's config.
check-manifest:
    cd {{project}} && PYTHONPATH=. uv run --project supervisor python tools/emit_manifest.py \
        --check ~/vantage/profiles/buddy.vehicle.toml

# ── Preflight ────────────────────────────────────────────

# Full pre-commit quality check
preflight: lint test-all check-parity
    @echo ""
    @echo "✓ All checks passed — ready to commit."

# ── CAD (SolidWorks over COM; see .claude/skills/solidworks) ──

# Copy repo CAD/ to the Windows mirror SolidWorks works on
cad-push *args:
    python3 {{project}}/tools/sw.py push {{args}}

# Copy the Windows mirror back into CAD/ (close docs in SolidWorks first; -n = dry run)
cad-pull *args:
    python3 {{project}}/tools/sw.py pull {{args}}

# Attach to the running SolidWorks and list open documents
cad-probe:
    python3 {{project}}/tools/sw.py probe

# Slice printed parts headless in OrcaSlicer: grams, time, .3mf per part (--only plate,canopy)
cad-slice *args:
    {{project}}/tools/.venv/bin/python {{project}}/tools/slice.py {{args}}
