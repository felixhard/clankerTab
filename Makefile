APP_NAME = ClankerTab
BUILD_CONFIG = release
BIN_PATH = $(shell swift build -c $(BUILD_CONFIG) --show-bin-path)
APP_DIR = build/$(APP_NAME).app
INSTALL_DIR = /Applications

.PHONY: all build app install run clean kill

all: app

build:
	swift build -c $(BUILD_CONFIG)

app: build
	@echo "→ Bundling $(APP_NAME).app"
	@chmod -R u+w build 2>/dev/null || true
	@rm -rf build
	@mkdir -p $(APP_DIR)/Contents/MacOS
	@mkdir -p $(APP_DIR)/Contents/Resources
	@cp $(BIN_PATH)/$(APP_NAME) $(APP_DIR)/Contents/MacOS/$(APP_NAME)
	@cp Resources/Info.plist $(APP_DIR)/Contents/Info.plist
	@if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns $(APP_DIR)/Contents/Resources/; fi
	@if [ -f Resources/claude.svg ]; then cp Resources/claude.svg $(APP_DIR)/Contents/Resources/; fi
	@codesign --force --sign - "$(APP_DIR)"
	@touch $(APP_DIR)
	@echo "✓ $(APP_DIR)"

install: app
	@pkill -x $(APP_NAME) 2>/dev/null || true
	@mkdir -p $(INSTALL_DIR)
	@rm -rf $(INSTALL_DIR)/$(APP_NAME).app
	@cp -R $(APP_DIR) $(INSTALL_DIR)/
	@xattr -dr com.apple.quarantine $(INSTALL_DIR)/$(APP_NAME).app 2>/dev/null || true
	@echo "✓ Installed to $(INSTALL_DIR)/$(APP_NAME).app"

run: install
	@open $(INSTALL_DIR)/$(APP_NAME).app
	@echo "✓ Launched $(APP_NAME)"

kill:
	@pkill -x $(APP_NAME) 2>/dev/null || true

clean:
	@rm -rf .build build
