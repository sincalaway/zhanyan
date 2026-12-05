#!/usr/bin/env bash
# 构建 Web 版并发布到 GitHub Pages（gh-pages 分支）。
# 用法：bash tool/deploy_web.sh   （需已配置 git 推送权限）
set -euo pipefail
cd "$(dirname "$0")/.."
flutter build web --release --base-href /zhanyan/ --no-wasm-dry-run
REV=$(git rev-parse --short HEAD)
TMP=$(mktemp -d)
cp -r build/web/. "$TMP"
cd "$TMP"
find . -name '*.symbols' -delete
cp sw_killswitch.js flutter_service_worker.js && rm sw_killswitch.js
cp index.html 404.html
touch .nojekyll
git init -q -b gh-pages
git add -A
git -c user.name=zhanyan-bot -c user.email=zhanyan-bot@users.noreply.github.com commit -qm "deploy: Web 版 $REV"
git ${GIT_EXTRA:-} push -qf https://github.com/sincalaway/zhanyan.git gh-pages
echo "deployed $REV → https://sincalaway.github.io/zhanyan/"
