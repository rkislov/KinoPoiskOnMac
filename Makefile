APP := dist/Кинопоиск.app

.PHONY: build run check

build:
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp macos/Info.plist "$(APP)/Contents/Info.plist"
	cp macos/AppIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	cp LICENSE NOTICE "$(APP)/Contents/Resources/"
	CGO_ENABLED=1 MACOSX_DEPLOYMENT_TARGET=14.0 go build -trimpath -o "$(APP)/Contents/MacOS/KinoPoiskOnMac" .
	codesign --force --sign - "$(APP)"

run: build
	open "$(APP)"

check: build
	go vet ./...
	plutil -lint "$(APP)/Contents/Info.plist"
	codesign --verify --strict "$(APP)"
