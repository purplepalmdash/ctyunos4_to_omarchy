// 用本地 sharp 把 app/web/icon.svg 渲染成多个尺寸的 PNG（桌面图标注册用）
const sharp = require('sharp');
const path = require('path');
(async () => {
  const src = path.join(__dirname, '..', 'app', 'web', 'icon.svg');
  const outDir = path.join(__dirname, '..', 'icons');
  require('fs').mkdirSync(outDir, { recursive: true });
  for (const size of [48, 128, 256, 512]) {
    await sharp(src, { density: 384 }).resize(size, size).png().toFile(path.join(outDir, `nix-app-store-${size}.png`));
  }
  console.log('icons generated in', outDir);
})();