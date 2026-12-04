(() => {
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
        if (saving) { event.preventDefault(); return; }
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
        if (!dragging || saving || dragging.closest('[data-drop-stage]') === lane) return;
        event.preventDefault();
        event.dataTransfer.dropEffect = 'move';
        lane.classList.add('drop-ready');
      });
      lane.addEventListener('dragleave', event => {
        if (!lane.contains(event.relatedTarget)) lane.classList.remove('drop-ready');
      });
      lane.addEventListener('drop', async event => {
        if (!dragging || saving || dragging.closest('[data-drop-stage]') === lane) return;
        event.preventDefault();
        lane.classList.remove('drop-ready');
        const updatePath = dragging.dataset.leadUpdate;
        saving = true;
        showFeedback('Saving stage…');
        try {
          const result = await fetch(updatePath, {
            method: 'PATCH',
            headers: {
              Accept: 'application/json',
              'Content-Type': 'application/json',
              'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content
            },
            body: JSON.stringify({lead:{version:dragging.dataset.leadVersion,status:lane.dataset.dropStage}})
          });
          if (result.status === 409) {
            showFeedback('This lead changed. Reload the board before moving it again.');
            return;
          }
          if (!result.ok || !(result.headers.get('content-type') || '').includes('application/json')) throw new Error();
          window.location.reload();
        } catch {
          showFeedback('The stage could not be saved. The board has kept the original stage.');
          saving = false;
        }
      });
    });
  }
})();
