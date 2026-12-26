# WallPaper — 构建与测试

APP := dist/WallPaper.app

.PHONY: help build release test app package run clean

help:
	@echo "make build   — 调试构建"
	@echo "make release — 发布构建"
	@echo "make test    — 运行单元测试"
	@echo "make app     — 生成 dist/WallPaper.app（release）"
	@echo "make package — 生成可分发的 dist/WallPaper-1.0.dmg"
	@echo "make run     — 构建并启动 App"
	@echo "make clean   — 清理构建产物"

build:
	swift build

release:
	swift build -c release

test:
	swift test

app:
	./scripts/build-app.sh release

package:
	./scripts/package.sh

run: app
	open $(APP)

clean:
	rm -rf .build dist

