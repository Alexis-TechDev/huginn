(() => {
  const recoveryPath = document.body.dataset.crmRecoveryPath || '/workspace';
  let discarded = false;
  let pendingDrop;

  function discardWorkspace(sessionExpired = false) {
    if (discarded) return;
    discarded = true;
    pendingDrop?.abort();
    const panel = document.createElement('main');
    panel.className = 'canvas';
    panel.tabIndex = -1;
    panel.setAttribute('role', 'alert');
    const heading = document.createElement('h1');
    heading.textContent = sessionExpired ? 'Session expired' : 'Workspace unavailable';
    const link = document.createElement('a');
    link.href = sessionExpired ? '/users/sign_in' : '/workspace';
    link.textContent = sessionExpired ? 'Sign in again' : 'Open workspace';
    panel.append(heading, link);
    delete document.body.dataset.crmRecoveryPath;
    document.body.replaceChildren(panel);
    panel.focus();
  }

  function accessDenied(response) {
    if (![401, 403, 404].includes(response.status) && response.type !== 'opaqueredirect') return false;
    discardWorkspace(response.status === 401 || response.type === 'opaqueredirect');
    return true;
  }

  window.addEventListener('pagehide', () => discardWorkspace());
  window.addEventListener('pageshow', event => {
    if (!event.persisted) return;
    discardWorkspace();
    window.location.replace(recoveryPath);
  });

  document.querySelectorAll('[data-note-bytes]').forEach(input => {
    const update = () => {
      const bytes = new TextEncoder().encode(input.value).length;
      input.form.querySelector('[data-note-limit]').textContent = `${bytes.toLocaleString()} of 4,000 bytes`;
      input.setCustomValidity(bytes > 4000 ? 'Keep your note within 4,000 UTF-8 bytes.' : '');
    };
    input.addEventListener('input', update);
    update();
  });
  document.querySelectorAll('[data-dismiss-flash]').forEach(button => {
    button.hidden = false;
    button.addEventListener('click', () => {
      button.closest('.flash').remove();
      document.querySelector('#workspace').focus();
    });
  });

  document.querySelectorAll('[data-chart-day]').forEach(select => {
    const chart = select.closest('.activity');
    const readout = chart.querySelector('[data-chart-readout]');
    select.addEventListener('change', () => {
      chart.querySelector('.histogram-day.is-selected')?.classList.remove('is-selected');
      chart.querySelectorAll('.histogram-day')[select.selectedIndex]?.classList.add('is-selected');
      readout.textContent = select.selectedOptions[0].dataset.count;
    });
    select.dispatchEvent(new Event('change'));
  });
  const board = document.querySelector('.board-scroll');
  if (board) {
    const feedback = document.querySelector('[data-board-feedback]');
    let dragging = null;
    let saving = false;
    const showFeedback = text => { feedback.hidden = false; feedback.textContent = text; };
    board.querySelectorAll('[data-lead-update]').forEach(card => {
      card.draggable = true;
      card.addEventListener('dragstart', event => {
        if (discarded || saving) { event.preventDefault(); return; }
        dragging = card;
        event.dataTransfer.effectAllowed = 'move';
        event.dataTransfer.setData('text/plain', card.querySelector('h3').textContent);
        card.classList.add('is-dragging');
      });
      card.addEventListener('dragend', () => {
        dragging = null;
        card.classList.remove('is-dragging');
        board.querySelectorAll('.drop-ready').forEach(lane => lane.classList.remove('drop-ready'));
      });
    });
    board.querySelectorAll('[data-drop-stage]').forEach(lane => {
      lane.addEventListener('dragover', event => {
        if (discarded || !dragging || saving || dragging.closest('[data-drop-stage]') === lane) return;
        event.preventDefault();
        event.dataTransfer.dropEffect = 'move';
        lane.classList.add('drop-ready');
      });
      lane.addEventListener('dragleave', event => {
        if (!lane.contains(event.relatedTarget)) lane.classList.remove('drop-ready');
      });
      lane.addEventListener('drop', async event => {
        if (discarded || !dragging || saving || dragging.closest('[data-drop-stage]') === lane) return;
        event.preventDefault();
        lane.classList.remove('drop-ready');
        const updatePath = dragging.dataset.leadUpdate;
        pendingDrop = new AbortController();
        saving = true;
        showFeedback('Saving stage…');
        try {
          const result = await fetch(updatePath, {
            method: 'PATCH',
            cache: 'no-store',
            redirect: 'manual',
            signal: pendingDrop.signal,
            headers: {
              Accept: 'application/json',
              'Content-Type': 'application/json',
              'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content
            },
            body: JSON.stringify({lead:{version:dragging.dataset.leadVersion,status:lane.dataset.dropStage}})
          });
          if (discarded || accessDenied(result)) return;
          // A stale CSRF token can obscure session expiry behind a 422.
          if (result.status === 409 || result.status === 422) {
            try {
              const fresh = await fetch(recoveryPath, {cache: 'no-store', redirect: 'manual', signal: pendingDrop.signal});
              if (discarded || accessDenied(fresh)) return;
              if (!fresh.ok) { discardWorkspace(); return; }
            } catch {
              discardWorkspace();
              return;
            }
            if (result.status === 409) {
              showFeedback('This lead changed. Reload the board before moving it again.');
              return;
            }
          }
          if (!result.ok || !(result.headers.get('content-type') || '').includes('application/json')) throw new Error();
          window.location.reload();
        } catch {
          if (discarded) return;
          showFeedback('The stage could not be saved. The board has kept the original stage.');
          saving = false;
        } finally {
          pendingDrop = undefined;
        }
      });
    });
  }
})();
