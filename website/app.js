(() => {
  const REPO = 'honlnk/HeYing';
  const LATEST_API = `https://api.github.com/repos/${REPO}/releases/latest`;
  const FALLBACK_URL = `https://github.com/${REPO}/releases/latest/download/HeYing_latest_aarch64.dmg`;

  const downloadBtn = document.getElementById('download-btn');
  const downloadLabel = document.getElementById('download-label');
  const releaseMeta = document.getElementById('release-meta');
  const copyBtn = document.getElementById('copy-cmd-btn');
  const installCmd = document.getElementById('install-cmd');

  function formatSize(bytes) {
    if (!bytes || typeof bytes !== 'number') return '';
    const mb = bytes / (1024 * 1024);
    return `${mb.toFixed(1)} MB`;
  }

  function formatDate(iso) {
    if (!iso) return '';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return '';
    return d.toISOString().slice(0, 10);
  }

  async function hydrateLatestRelease() {
    if (!downloadBtn || !downloadLabel || !releaseMeta) return;
    try {
      const resp = await fetch(LATEST_API, {
        headers: { Accept: 'application/vnd.github+json' },
      });
      if (!resp.ok) return;

      const release = await resp.json();
      const tag = release.tag_name || '';
      const version = tag.replace(/^v/, '');
      const assets = Array.isArray(release.assets) ? release.assets : [];

      // 优先选择带版本号的 aarch64.dmg（下载后文件名清晰），找不到再回退到固定别名
      const versionedDmg = assets.find(
        (a) =>
          typeof a.name === 'string' &&
          /^HeYing_.+_aarch64\.dmg$/.test(a.name) &&
          a.name !== 'HeYing_latest_aarch64.dmg'
      );
      const latestDmg = assets.find((a) => a.name === 'HeYing_latest_aarch64.dmg');
      const target = versionedDmg || latestDmg;

      if (target && target.browser_download_url) {
        downloadBtn.href = target.browser_download_url;
      } else {
        downloadBtn.href = FALLBACK_URL;
      }

      if (version) {
        downloadLabel.textContent = `下载 macOS 版 · v${version}`;
      }

      const parts = ['Apple Silicon（arm64）'];
      if (target && target.size) parts.push(formatSize(target.size));
      const dateStr = formatDate(release.published_at);
      if (dateStr) parts.push(`发布于 ${dateStr}`);
      releaseMeta.textContent = parts.join(' · ');
    } catch {
      // 网络受限或 API 限流时静默保留兜底直链（FALLBACK_URL），点击仍可下载最新版
    }
  }

  function setupCopyButton() {
    if (!copyBtn || !installCmd) return;
    let timer = null;

    copyBtn.addEventListener('click', async () => {
      const text = installCmd.textContent.trim();
      try {
        if (navigator.clipboard && navigator.clipboard.writeText) {
          await navigator.clipboard.writeText(text);
        } else {
          const area = document.createElement('textarea');
          area.value = text;
          area.style.position = 'fixed';
          area.style.opacity = '0';
          document.body.appendChild(area);
          area.select();
          document.execCommand('copy');
          document.body.removeChild(area);
        }
        copyBtn.textContent = '已复制';
        copyBtn.classList.add('copied');
        if (timer) clearTimeout(timer);
        timer = setTimeout(() => {
          copyBtn.textContent = '复制命令';
          copyBtn.classList.remove('copied');
        }, 2000);
      } catch {
        copyBtn.textContent = '请手动复制';
      }
    });
  }

  hydrateLatestRelease();
  setupCopyButton();
})();
