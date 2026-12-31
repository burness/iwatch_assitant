.PHONY: project test test-ios build-ios build-watch check

project:
	xcodegen generate

test:
	swift test --package-path Packages/WristNoteCore

test-ios:
	xcodebuild test -project WristNote.xcodeproj -scheme WristNote \
		-destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
		CODE_SIGNING_ALLOWED=NO

build-ios:
	xcodebuild -project WristNote.xcodeproj -scheme WristNote \
		-destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
		CODE_SIGNING_ALLOWED=NO build

build-watch:
	xcodebuild -project WristNote.xcodeproj -scheme WristNoteWatch \
		-destination 'generic/platform=watchOS' \
		CODE_SIGNING_ALLOWED=NO build

check: test build-ios build-watch
