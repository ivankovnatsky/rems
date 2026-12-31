.PHONY: build-release test clean

build-release:
	swift build --configuration release -Xswiftc -warnings-as-errors
	@swift build --configuration release --show-bin-path

test:
	swift test -Xswiftc -warnings-as-errors

clean:
	swift package clean
