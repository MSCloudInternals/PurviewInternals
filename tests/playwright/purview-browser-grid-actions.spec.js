const { expect, selectors, test } = require('playwright/test');
const {
  clickGridRowAction,
  registerMutationGridActionSelector,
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

function click(page, action = 'Edit', timeout = 1000) {
  return clickGridRowAction(page, sectionLabel, groupName, action, timeout);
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

for (const [label, buttons] of [
  ['unlabeled', '<button id="first"></button><button id="second"></button>'],
  ['hidden', '<button id="hidden" title="Edit" hidden></button>'],
  ['disabled', '<button id="disabled" title="Edit" disabled></button>'],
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

for (const [label, target, position, markup, error] of [
  ['row uniqueness', '[role="grid"]', 'beforeend', row(groupName, remove), /Ambiguous exact name cell/],
  ['action uniqueness', '#delete', 'afterend', '<button aria-label="Delete"></button>', /Ambiguous action/],
  ['name cell ownership', '[role="gridcell"][aria-colindex="2"]', null, nestedWrongColumn, /Ambiguous name column/],
]) {
  test(`re-checks ${label} after the trial click`, async ({ page }) => {
    await loadGrid(page, grid(row(groupName, remove)));
    const changingPage = {
      locator(selector) {
        const action = page.locator(selector);
        return {
          async click(options) {
            await action.click(options);
            if (options.trial) {
              await page.evaluate(({ target, position, markup }) => {
                const element = document.querySelector(target);
                if (position) {
                  element.insertAdjacentHTML(position, markup);
                } else {
                  element.innerHTML = markup;
                }
              }, { target, position, markup });
            }
          },
        };
      },
    };

    await expect(click(changingPage, 'Delete')).rejects.toThrow(error);
    expect(await clicks(page)).toEqual([]);
  });
}
