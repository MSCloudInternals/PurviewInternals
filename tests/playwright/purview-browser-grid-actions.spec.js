const fs = require('node:fs');
const { expect, selectors, test } = require('playwright/test');
const {
  clickGridRowAction,
  registerMutationGridActionSelector,
  runPurviewBrowserCapture,
} = require('../../build/capture-purview-browser-endpoints');

const sectionLabel = 'Fixture groups';
const groupName = "Fixture's group";
const edit = '<button id="edit" title="Edit" aria-label="Edit">Edit</button>';
const remove = '<button id="delete" aria-label="Delete">Delete</button>';
const nestedWrongColumn = `<div role="grid" aria-label="Nested fixture groups">
  <div role="row">
    <div role="gridcell" aria-colindex="2"></div>
    <div role="gridcell" aria-colindex="1">${groupName}</div>
    <div role="gridcell" aria-colindex="3"><button id="nested-delete" title="Delete"></button></div>
  </div>
</div>`;
const headers = `<div role="row">
  <div role="columnheader" aria-colindex="1">Description</div>
  <div role="columnheader" aria-colindex="2">Group name</div>
  <div role="columnheader" aria-colindex="3">Actions</div>
</div>`;

function row(name, buttons, description = '') {
  return `<div role="row">
    <div role="gridcell" aria-colindex="2"><span>${name}</span></div>
    <div role="gridcell" aria-colindex="1">${description}</div>
    <div role="gridcell" aria-colindex="3">${buttons}</div>
  </div>`;
}

function grid(rows, label = sectionLabel, header = headers) {
  return `<div role="grid" aria-label="${label}">${header}${rows}</div>`;
}

async function loadGrid(page, markup) {
  await page.setContent(markup);
  await page.evaluate(() => {
    window.fixtureClicks = [];
    document.addEventListener('click', event => window.fixtureClicks.push(event.target.id));
  });
}

function click(page, action = 'Edit', timeout = 1000, name = groupName) {
  return clickGridRowAction(page, sectionLabel, name, action, timeout);
}

function clicks(page) {
  return page.evaluate(() => window.fixtureClicks);
}

test.use({ launchOptions: { args: ['--host-resolver-rules=MAP * ~NOTFOUND'] } });

test.beforeAll(async () => registerMutationGridActionSelector(selectors));

test('uses only the intended grid and the indexed name column, independent of button order', async ({ page }) => {
  await loadGrid(page,
    grid(row(groupName, '<button id="other-grid" title="Edit"></button>'), 'Other groups')
    + grid(row('Another group', '<button id="wrong-column" title="Edit"></button>', groupName)
      + row(groupName + ' archive', '<button id="overlap" title="Edit"></button>')
      + row(groupName, remove + '<button id="unlabeled"></button>' + edit)));

  await click(page);
  await click(page, 'Delete');
  expect(await clicks(page)).toEqual(['edit', 'delete']);
});

test('times out when the exact text exists only in a non-name cell or a different grid', async ({ page }) => {
  await loadGrid(page, grid(row('Another group', edit, groupName)) + grid(row(groupName, edit), 'Other groups'));

  await expect(click(page, 'Edit', 350)).rejects.toThrow(/TimeoutError|Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

test('clicks neither Delete when only a nested grid’s wrong column supplies the parent name text', async ({ page }) => {
  await loadGrid(page, grid(row(nestedWrongColumn, remove)));

  const outcome = await click(page, 'Delete').catch(error => error);
  expect(await clicks(page)).toEqual([]);
  expect(outcome).toBeInstanceOf(Error);
  expect(outcome.message).toMatch(/Ambiguous name column/);
});

test('rejects exact text from a native row nested in the name cell', async ({ page }) => {
  await loadGrid(page, grid(row(`<table><tbody><tr><td>${groupName}</td></tr></tbody></table>`, remove)));

  await expect(click(page, 'Delete')).rejects.toThrow(/Ambiguous name column/);
  expect(await clicks(page)).toEqual([]);
});

for (const role of ['table', 'treegrid', 'TABLE', 'TreeGrid']) {
  test(`ignores both rows and action buttons inside a nested ARIA ${role}`, async ({ page }) => {
    await loadGrid(page, grid(
      `<div role="${role}">${row(groupName, remove)}</div>`
      + row(groupName, `<div role="${role}"><button id="nested-action" title="Delete">Delete</button></div>`),
    ));

    await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
    expect(await clicks(page)).toEqual([]);
  });
}

test('recognizes mixed-case grid roles and excludes mixed-case nested grids', async ({ page }) => {
  const nested = grid(row('Decoy group', remove), sectionLabel).replace('role="grid"', 'role="GrId"');
  const markup = grid(row(groupName, edit) + nested)
    .replace(/role="(grid|row|gridcell|columnheader)"/g, (_, role) =>
      `role="${role === 'grid' ? 'GrId' : role.toUpperCase()}"`);
  await loadGrid(page, markup);
  await click(page);
  await expect(click(page, 'Delete', 350, 'Decoy group')).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual(['edit']);
});

test('ignores indexed ARIA rows inside a nested native table', async ({ page }) => {
  await loadGrid(page, grid(`<table><tbody><tr role="row">
    <td role="gridcell" aria-colindex="2">${groupName}</td>
    <td role="gridcell">${remove}</td>
  </tr></tbody></table>`));

  await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

test('excludes rows and buttons inside a native grid caption', async ({ page }) => {
  await loadGrid(page, `<table role="grid" aria-label="${sectionLabel}">
    <caption>${row(groupName, remove)}</caption>
    <thead><tr role="row"><th role="columnheader" aria-colindex="2">Name</th></tr></thead>
  </table>`);

  await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

test('clicks neither Delete when an inner row shares the outer row’s grid', async ({ page }) => {
  const inner = row(groupName, '<button id="nested-delete" title="Delete"></button>');
  await loadGrid(page, grid(row(`Outer group ${inner}`, remove)));

  await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

test('ignores an inner row behind layout and rowgroup wrappers', async ({ page }) => {
  const inner = row(groupName, '<button id="wrapped-delete" title="Delete"></button>');
  await loadGrid(page, grid(`<div role="row"><div><div role="rowgroup">${inner}</div></div></div>`));

  await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

test('ignores an apparent Name cell wrapped inside another cell', async ({ page }) => {
  const inner = `<div><div role="gridcell" aria-colindex="2">${groupName}</div></div>`;
  await loadGrid(page, grid(row('Outer group', remove, inner)));

  await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

test('rejects name text supplied by a cell nested inside the Name cell', async ({ page }) => {
  await loadGrid(page, grid(row(`<span role="gridcell">${groupName}</span>`, remove)));

  await expect(click(page, 'Delete')).rejects.toThrow(/Ambiguous name column/);
  expect(await clicks(page)).toEqual([]);
});

test('ignores a Delete button inside an action cell nested within another cell', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, `<div role="gridcell">${remove}</div>`)));

  await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

test('uses rows inside a grid-owned ARIA rowgroup and layout wrapper', async ({ page }) => {
  await loadGrid(page, grid(`<div role="rowgroup"><div>${row(groupName, remove)}</div></div>`));
  await click(page, 'Delete');
  expect(await clicks(page)).toEqual(['delete']);
});

test('uses rows in native table sections when the grid contract is explicit', async ({ page }) => {
  await loadGrid(page, `<table role="grid" aria-label="${sectionLabel}">
    <thead><tr role="row"><th role="columnheader" aria-colindex="2">Name</th></tr></thead>
    <tbody><tr role="row">
      <td role="gridcell" aria-colindex="2">${groupName}</td>
      <td role="gridcell" aria-colindex="3">${remove}</td>
    </tr></tbody>
  </table>`);
  await click(page, 'Delete');
  expect(await clicks(page)).toEqual(['delete']);
});

test('rejects an unindexed name header even when its position looks usable', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, edit), sectionLabel, headers.replace(' aria-colindex="2"', '')));

  await expect(click(page)).rejects.toThrow(/unique name column/);
  expect(await clicks(page)).toEqual([]);
});

test('rejects multiple grids with the section label even when only one has the group', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, edit)) + grid(row('Another group', remove)));

  await expect(click(page)).rejects.toThrow(/Ambiguous mutation grid/);
  expect(await clicks(page)).toEqual([]);
});

test('rejects duplicate exact name cells even when only one has the action', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, edit) + row(groupName, remove)));

  await expect(click(page)).rejects.toThrow(/Ambiguous exact name cell/);
  expect(await clicks(page)).toEqual([]);
});

test('rejects duplicate action labels even when one control is hidden', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, edit + '<button hidden aria-label="Edit"></button>')));

  await expect(click(page)).rejects.toThrow(/Ambiguous action/);
  expect(await clicks(page)).toEqual([]);
});

test('rejects conflicting action labels', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, '<button id="conflict" title="Edit" aria-label="Delete"></button>')));

  await expect(click(page)).rejects.toThrow(/Conflicting labels/);
  expect(await clicks(page)).toEqual([]);
});

test('rejects a title matching Delete when aria-labelledby resolves to Edit', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, '<button id="conflict" title="Delete" aria-labelledby="action">Delete</button>'))
    + '<span id="action">Edit</span>');

  await expect(click(page, 'Delete')).rejects.toThrow(/Conflicting labels/);
  expect(await clicks(page)).toEqual([]);
});

test('rejects a referenced action label whose aria-label overrides its text', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, '<button id="conflict" title="Delete" aria-labelledby="action">Delete</button>'))
    + '<span role="img" id="action" aria-label="Edit">Delete</span>');

  await expect(click(page, 'Delete')).rejects.toThrow(/Conflicting labels/);
  expect(await clicks(page)).toEqual([]);
});

test('accepts a consistent aria-labelledby action label', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, '<button id="delete" title="Delete" aria-labelledby="action">Delete</button>'))
    + '<span hidden id="action">Delete</span>');

  await click(page, 'Delete');
  expect(await clicks(page)).toEqual(['delete']);
});

test('checks accessible labels on button descendants', async ({ page }) => {
  for (const icon of [
    '<svg role="img" aria-label="Delete"></svg>',
    '<span><span role="img" aria-label="Delete">Edit</span></span>',
    '<svg role="img" aria-labelledby="icon-label"><title id="icon-label">Delete</title></svg>',
  ]) {
    await loadGrid(page, grid(row(groupName, `<button title="Edit">${icon}</button>`)));
    await expect(click(page)).rejects.toThrow(/Conflicting labels/);
    expect(await clicks(page)).toEqual([]);
  }

  await loadGrid(page, grid(row(groupName, '<button id="edit" title="Edit"><svg role="img" aria-label="Edit"></svg></button>')));
  await click(page);
  expect(await clicks(page)).toHaveLength(1);
});

for (const attribute of ['hidden', 'style="display:none"', 'style="visibility:hidden"']) {
  test(`ignores name fragments suppressed by ${attribute}`, async ({ page }) => {
    await loadGrid(page, grid(row(`Tar<span ${attribute}>get</span>`, remove)));

    await expect(click(page, 'Delete', 350, 'Target')).rejects.toThrow(/Timeout .* exceeded/);
    expect(await clicks(page)).toEqual([]);
    await click(page, 'Delete', 1000, 'Tar');
    expect(await clicks(page)).toEqual(['delete']);
  });
}

for (const [label, markup, name] of [
  ['visually rendered aria-hidden suffix', 'Target<span aria-hidden="true"> archive</span>', 'Target'],
  ['collapsed double spaces', 'Copilot  Printer 123', 'Copilot Printer 123'],
  ['CSS-transformed casing', '<span style="text-transform: capitalize">target</span>', 'Target'],
  ['transparent text', 'Tar<span style="opacity: 0">get</span>', 'Target'],
]) {
  test(`rejects an apparent Name match with ${label}`, async ({ page }) => {
    await loadGrid(page, grid(row(markup, remove)));
    await expect(click(page, 'Delete', 350, name)).rejects.toThrow(/Timeout .* exceeded/);
    expect(await clicks(page)).toEqual([]);
  });
}

for (const [label, button, reference] of [
  ['visible text', '<button title="Edit">Delete</button>', ''],
  ['visible text and a nested accessible label', '<button title="Edit" aria-labelledby="ref">Delete</button>',
    '<span id="ref"><span role="img" aria-label="Delete">Edit</span></span>'],
  ['a nested accessible label alone', '<button title="Edit" aria-labelledby="ref">Edit</button>',
    '<span id="ref"><span role="img" aria-label="Delete">Edit</span></span>'],
]) {
  test(`rejects Edit when ${label} indicates Delete`, async ({ page }) => {
    await loadGrid(page, grid(row(groupName, button)) + reference);
    await expect(click(page)).rejects.toThrow(/Conflicting labels/);
    expect(await clicks(page)).toEqual([]);
  });
}

test('rejects a hidden Name cell even if its action is visible', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, remove).replace('role="gridcell"', 'hidden role="gridcell"')));

  await expect(click(page, 'Delete', 350)).rejects.toThrow(/Timeout .* exceeded/);
  expect(await clicks(page)).toEqual([]);
});

for (const [span, onHeader] of [['colspan', true], ['rowspan', true], ['colspan', false], ['rowspan', false]]) {
  test(`rejects native ${span} on the Name ${onHeader ? 'header' : 'cell'}`, async ({ page }) => {
    const attribute = `${span}="2"`;
    await loadGrid(page, `<table role="grid" aria-label="${sectionLabel}">
      <thead><tr role="row"><th ${onHeader ? attribute : ''} role="columnheader" aria-colindex="2">Name</th></tr></thead>
      <tbody><tr role="row">
        <td ${onHeader ? '' : attribute} role="gridcell" aria-colindex="2">${groupName}</td><td>${remove}</td>
      </tr></tbody>
    </table>`);

    await expect(click(page, 'Delete')).rejects.toThrow(onHeader ? /unique name column/ : /Ambiguous name column/);
    expect(await clicks(page)).toEqual([]);
  });
}

for (const [label, buttons] of [
  ['unlabeled', '<button id="first"></button><button id="second"></button>'],
  ['hidden', '<button id="hidden" title="Edit" hidden></button>'],
  ['disabled', '<button id="disabled" title="Edit" disabled></button>'],
  ['aria-hidden', '<button id="aria-hidden" title="Edit" aria-hidden="true"></button>'],
  ['aria-disabled', '<button id="aria-disabled" title="Edit" aria-disabled="true"></button>'],
]) {
  test(`times out before clicking ${label} controls`, async ({ page }) => {
    await loadGrid(page, grid(row(groupName, buttons)));

    await expect(click(page, 'Edit', 350)).rejects.toThrow(/TimeoutError|Timeout .* exceeded/);
    expect(await clicks(page)).toEqual([]);
  });
}

test('clicks when the exact row appears within the action deadline', async ({ page }) => {
  await loadGrid(page, grid(''));
  await page.evaluate(markup => {
    setTimeout(() => document.querySelector('[role="grid"]').insertAdjacentHTML('beforeend', markup), 150);
  }, row(groupName, edit));

  await click(page);
  expect(await clicks(page)).toEqual(['edit']);
});

// Inject DOM changes after the real scroll or immediately before the bound click.
function changingPage(page, { afterScroll, beforeClick, afterClick }) {
  return {
    locator(selector) {
      return {
        async elementHandle(options) {
          const button = await page.locator(selector).elementHandle(options);
          return {
            evaluateHandle: button.evaluateHandle.bind(button),
            dispose: button.dispose.bind(button),
            async scrollIntoViewIfNeeded(options) {
              await button.scrollIntoViewIfNeeded(options);
              await afterScroll?.();
            },
            async click(options) {
              await beforeClick?.();
              await button.click(options);
              await afterClick?.();
            },
          };
        },
      };
    },
  };
}

for (const [label, target, position, markup, error] of [
  ['row uniqueness', '[role="grid"]', 'beforeend', row(groupName, remove), /Ambiguous exact name cell/],
  ['action uniqueness', '#delete', 'afterend', '<button aria-label="Delete"></button>', /Ambiguous action/],
  ['name cell ownership', '[role="gridcell"][aria-colindex="2"]', null, nestedWrongColumn, /Ambiguous name column/],
]) {
  test(`re-checks ${label} after scrolling the bound element`, async ({ page }) => {
    await loadGrid(page, grid(row(groupName, remove)));
    const fixture = changingPage(page, {
      afterScroll: () => page.evaluate(({ target, position, markup }) => {
        const element = document.querySelector(target);
        if (position) {
          element.insertAdjacentHTML(position, markup);
        } else {
          element.innerHTML = markup;
        }
      }, { target, position, markup }),
    });

    await expect(click(fixture, 'Delete')).rejects.toThrow(error);
    expect(await clicks(page)).toEqual([]);
  });
}

for (const change of ['move the button', 'change the name']) {
  test(`blocks a scroll-triggered decoy after the guard is armed: ${change}`, async ({ page }) => {
    await loadGrid(page, '<div style="height: 2500px"></div>' + grid(row(groupName, remove) + row('Decoy group', '')));
    const fixture = changingPage(page, {
      beforeClick: () => page.evaluate(async change => {
        window.scrollTo(0, 0);
        await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
        const overlay = document.createElement('div');
        overlay.style.cssText = 'position: fixed; inset: 0; z-index: 1000';
        document.body.append(overlay);
        window.addEventListener('scroll', () => {
          const button = document.querySelector('#delete');
          const row = button.closest('[role="row"]');
          if (change === 'move the button') {
            row.nextElementSibling.querySelector('[aria-colindex="3"]').append(button);
          } else {
            row.querySelector('[aria-colindex="2"]').textContent = 'Decoy group';
          }
          window.fixtureChangedDuringClick = button.isConnected;
          overlay.remove();
        }, { once: true });
      }, change),
    });

    await expect(click(fixture, 'Delete', 1500)).rejects.toThrow(/changed before click dispatch/);
    expect(await page.evaluate(() => window.fixtureChangedDuringClick)).toBe(true);
    expect(await clicks(page)).toEqual([]);
  });
}

test('rejects moving the button into a different row even when that row takes the exact name', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, remove) + row('Decoy group', '')));
  const fixture = changingPage(page, {
    beforeClick: () => page.evaluate(() => {
      const button = document.querySelector('#delete');
      const row = button.closest('[role="row"]');
      const nextRow = row.nextElementSibling;
      const cell = '[aria-colindex="2"]';
      nextRow.querySelector(cell).textContent = row.querySelector(cell).textContent;
      row.querySelector(cell).textContent = 'Another group';
      nextRow.querySelector('[aria-colindex="3"]').append(button);
    }),
  });

  await expect(click(fixture, 'Delete')).rejects.toThrow(/changed before click dispatch/);
  expect(await clicks(page)).toEqual([]);
});

for (const change of ['navigation', 'document replacement']) {
  test(`does not click a matching button in a new document after ${change}`, async ({ page }) => {
    const markup = grid(row(groupName, remove));
    await loadGrid(page, markup);
    const fixture = changingPage(page, {
      async beforeClick() {
        if (change === 'navigation') {
          await page.goto('data:text/html,new-document');
        }
        await loadGrid(page, markup);
      },
    });

    await expect(click(fixture, 'Delete')).rejects.toThrow(/not attached|destroyed|Cannot find context|changed before click dispatch/);
    expect(await clicks(page)).toEqual([]);
  });
}

for (const change of ['move button', 'rename row', 'stop propagation']) {
  test(`does not report a click when document capture intervenes: ${change}`, async ({ page }) => {
    await loadGrid(page, grid(row(groupName, remove) + row('Decoy group', '')));
    await page.evaluate(change => {
      const button = document.querySelector('#delete');
      button.addEventListener('click', () => window.fixtureClicks.push('target'));
      document.addEventListener('click', event => {
        window.fixtureDocumentCapture = true;
        const row = button.closest('[role="row"]');
        if (change === 'move button') {
          row.nextElementSibling.querySelector('[aria-colindex="3"]').append(button);
        } else if (change === 'rename row') {
          row.querySelector('[aria-colindex="2"]').textContent = 'Decoy group';
        } else {
          event.stopImmediatePropagation();
        }
      }, { capture: true, once: true });
    }, change);

    await expect(click(page, 'Delete')).rejects.toThrow(/changed before click dispatch/);
    expect(await page.evaluate(() => window.fixtureDocumentCapture)).toBe(true);
    expect(await clicks(page)).toEqual([]);
  });
}

test('a pre-existing window capture listener sees one trusted pointer sequence and click', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, remove)));
  await page.evaluate(() => {
    window.fixturePointerEvents = [];
    for (const type of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
      window.addEventListener(type, event => {
        window.fixturePointerEvents.push([event.type, event.isTrusted]);
      }, true);
    }
  });

  await click(page, 'Delete');
  expect(await page.evaluate(() => window.fixturePointerEvents)).toEqual([
    ['pointerdown', true], ['mousedown', true], ['pointerup', true], ['mouseup', true], ['click', true],
  ]);
  expect(await clicks(page)).toEqual(['delete']);
});

test('blocks a moved button click before later document capture listeners run', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, remove) + row('Decoy group', '')));
  await page.evaluate(() => {
    document.addEventListener('click', () => {
      const button = document.querySelector('#delete');
      const decoy = button.closest('[role="row"]').nextElementSibling;
      decoy.querySelector('[aria-colindex="3"]').append(button);
      window.fixtureMovedButton = true;
    }, { capture: true, once: true });
  });
  const fixture = changingPage(page, {
    beforeClick: () => page.evaluate(() => {
      document.addEventListener('click', () => window.fixtureClicks.push('late document listener'), true);
    }),
  });

  await expect(click(fixture, 'Delete')).rejects.toThrow(/changed before click dispatch/);
  expect(await page.evaluate(() => window.fixtureMovedButton)).toBe(true);
  expect(await clicks(page)).toEqual([]);
});

test('suppresses re-entrant clicks both before and after the trusted activation', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, remove)));
  await page.evaluate(() => {
    window.fixtureNestedAttempts = [];
    const button = document.querySelector('#delete');
    for (const type of ['mousedown', 'click']) {
      button.addEventListener(type, () => {
        window.fixtureNestedAttempts.push(type);
        button.click();
      }, { once: true });
    }
  });

  await click(page, 'Delete');
  expect(await page.evaluate(() => window.fixtureNestedAttempts)).toEqual(['mousedown', 'click']);
  expect(await clicks(page)).toEqual(['delete']);
});

test('blocks a second trusted click while the guard is still armed', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, remove)));
  const fixture = changingPage(page, {
    async afterClick() {
      const target = await page.locator('#delete').boundingBox();
      await page.mouse.click(target.x + target.width / 2, target.y + target.height / 2);
    },
  });

  await click(fixture, 'Delete');
  expect(await clicks(page)).toEqual(['delete']);
});

for (const key of ['Enter', 'Space']) {
  test(`suppresses focused-button activation by ${key} while armed`, async ({ page }) => {
    await loadGrid(page, grid(row(groupName, remove)));
    const fixture = changingPage(page, {
      async beforeClick() {
        await page.locator('#delete').focus();
        await page.keyboard.press(key);
        expect(await clicks(page)).toEqual([]);
      },
    });

    await click(fixture, 'Delete');
    expect(await clicks(page)).toEqual(['delete']);
  });
}

test('blocks click when mousedown sets aria-disabled', async ({ page }) => {
  await loadGrid(page, grid(row(groupName, remove)));
  await page.locator('#delete').evaluate(button => {
    button.addEventListener('mousedown', () => button.setAttribute('aria-disabled', 'true'), { once: true });
  });

  await expect(click(page, 'Delete')).rejects.toThrow(/changed before click dispatch/);
  await expect(page.locator('#delete')).toHaveAttribute('aria-disabled', 'true');
  expect(await clicks(page)).toEqual([]);
});

async function createGroupFixture(page, testInfo, { inputAttributes = '', saveAttributes = '', coverSave = false } = {}) {
  const outputPath = testInfo.outputPath('capture.json');
  const portalHost = 'portal.example.test';
  await page.route('**/*', route => new URL(route.request().url()).host === portalHost
    ? route.fulfill({ contentType: 'text/html', body: `
      <button role="button" aria-label="${sectionLabel}">Groups</button>
      <button role="menuitem">New group</button>
      <div role="dialog" aria-label="Create group">
        <form onsubmit="event.preventDefault(); window.fixtureSaves++">
          <label>Group name <input ${inputAttributes}></label>
          <label>File extension <input></label>
          <button type="button" onclick="window.fixtureAdded = true;
            ${coverSave ? "document.querySelector('#overlay').hidden = false" : ''}">Add</button>
          <button type="submit" ${saveAttributes}>Save</button>
        </form>
      </div>
      <div id="overlay" hidden style="position:fixed; inset:0; z-index:1"></div>
      <script>window.fixtureSaves = 0</script>` })
    : route.abort());
  const fixturePage = {
    goto: page.goto.bind(page),
    on: page.on.bind(page),
    evaluate: page.evaluate.bind(page),
    locator: page.locator.bind(page),
    getByRole: page.getByRole.bind(page),
    async waitForTimeout() {},
  };

  const capture = runPurviewBrowserCapture({ page: fixturePage }, {
    capturePlan: {
      PortalHost: portalHost,
      MutationFlows: [{
        flowType: 'FileExtensionGroup',
        sectionLabel,
        createMenuItem: 'New group',
        createDialogLabel: 'Create group',
        groupNamePrefix: 'Synthetic recovery fixture',
      }],
    },
    discoveryPlan: {},
    outputPath,
    includeMutationFlows: true,
  });
  return { capture, outputPath };
}

test('blocks Save when an overlay delays the click and the input changes', async ({ page }, testInfo) => {
  const { capture, outputPath } = await createGroupFixture(page, testInfo, { coverSave: true });
  const aborted = expect(capture).rejects.toThrow(/form changed before Save click dispatch/);
  const receiptPath = outputPath + '.recovery.jsonl';
  await expect.poll(() => fs.existsSync(receiptPath)).toBe(true);
  await page.evaluate(() => {
    const overlay = document.querySelector('#overlay');
    const { x, y, width, height } = document.querySelector('button[type="submit"]').getBoundingClientRect();
    if (document.elementFromPoint(x + width / 2, y + height / 2) !== overlay) {
      throw new Error('The fixture overlay did not cover Save.');
    }
    document.querySelector('input').value = 'Decoy';
    overlay.remove();
  });

  await aborted;
  expect(await page.evaluate(() => window.fixtureSaves)).toBe(0);
  expect(JSON.parse(fs.readFileSync(receiptPath, 'utf8')).groupName).toMatch(/^Synthetic recovery fixture \d+$/);
});

test('a maxlength-truncated group name aborts the flow before a receipt or submit', async ({ page }, testInfo) => {
  const { capture, outputPath } = await createGroupFixture(page, testInfo, { inputAttributes: 'maxlength="20"' });
  await expect(capture).rejects.toThrow(/Group name input differs/);
  await expect(page.getByLabel('Group name')).toHaveValue('Synthetic recovery f');
  expect(await page.evaluate(() => window.fixtureSaves)).toBe(0);
  expect(fs.existsSync(outputPath)).toBe(false);
  expect(fs.existsSync(outputPath + '.recovery.jsonl')).toBe(false);
});

for (const change of ['change the name', 'replace the dialog']) {
  test(`aborts when the form changes while Save is disabled: ${change}`, async ({ page }, testInfo) => {
    const { capture, outputPath } = await createGroupFixture(page, testInfo, { saveAttributes: 'disabled' });
    const aborted = expect(capture).rejects.toThrow(change === 'change the name'
      ? /Group name input differs/
      : /create dialog changed|not attached/);
    await page.waitForFunction(() => window.fixtureAdded);
    await expect(page.getByRole('button', { name: 'Save' })).toBeDisabled();
    await page.evaluate(change => {
      let dialog = document.querySelector('[role="dialog"]');
      const input = dialog.querySelector('input');
      if (change === 'replace the dialog') {
        const replacement = dialog.cloneNode(true);
        replacement.querySelector('input').value = input.value;
        dialog.replaceWith(replacement);
        dialog = replacement;
      } else {
        input.value = 'Different group';
      }
      dialog.querySelector('button[type="submit"]').disabled = false;
    }, change);

    await aborted;
    expect(await page.evaluate(() => window.fixtureSaves)).toBe(0);
    expect(fs.existsSync(outputPath + '.recovery.jsonl')).toBe(false);
  });
}
