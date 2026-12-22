const indicator = document.querySelector('#health-value');
fetch('/healthz', { cache: 'no-store' })
  .then((response) => {
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    indicator.textContent = 'OK';
    indicator.classList.add('healthy');
  })
  .catch(() => {
    indicator.textContent = '—';
    indicator.setAttribute('title', 'Health endpoint unavailable');
  });
