const assert = require('node:assert/strict');
const { test } = require('node:test');
const vm = require('node:vm');
const { clickGridRowAction } = require('../../build/capture-purview-browser-endpoints');

const groupName = 'Fixture group';

function element(tag, attributes = {}, children = []) {
  const matches = selector => {
    const [, tagName, attribute, value] = /^(\w+)?(?:\[(\S+?)="([^"]*)"\])?$/.exec(selector);
    return (!tagName || tag === tagName) && (!attribute || attributes[attribute] === value);
  };
  const node = {
    get textContent() { return children.map(child => child.textContent ?? child).join(''); },
    getAttribute: name => attributes[name] ?? null,
    closest: selector => matches(selector) ? node : node.parent?.closest(selector) ?? null,
    querySelectorAll(selector) {
      return children.filter(child => typeof child !== 'string').flatMap(child => [
        ...(child.matches(selector) ? [child] : []),
        ...child.querySelectorAll(selector),
      ]);
    },
    querySelector: selector => node.querySelectorAll(selector)[0] ?? null,
    matches,
  };
  for (const child of children.filter(child => typeof child !== 'string')) {
    child.parent = node;
  }
  return node;
}

function row(name, ...buttons) {
  return element('div', { role: 'row' }, [
    element('div', { role: 'gridcell' }, [name]),
    element('div', { role: 'gridcell' }, buttons),
  ]);
}

function fixture(...buildRows) {
  const clicks = [];
  function button(id, attributes) {
    const control = element('button', attributes);
    control.click = () => clicks.push(id);
    return control;
  }
  const document = element('div', { role: 'grid' }, buildRows.map(build => build(button)));
  return {
    clicks,
    page: {
      async evaluate(callback, args) {
        return vm.runInNewContext(`(${callback})(args)`, { args, document });
      },
    },
  };
}

test('uses the exact name cell and selects labeled actions independently of button order', async () => {
  const { page, clicks } = fixture(
    button => row('Fixture group archive', button('wrong', { title: 'Edit' })),
    button => row(groupName,
      button('delete', { 'aria-label': 'Delete' }),
      button('other'),
      button('edit', { title: 'Edit', 'aria-label': 'Edit' })),
  );

  await clickGridRowAction(page, groupName, 'Edit');
  assert.deepEqual(clicks, ['edit']);
  await clickGridRowAction(page, groupName, 'Delete');
  assert.deepEqual(clicks, ['edit', 'delete']);
});

test('rejects a missing exact name cell even when row text includes the name', async () => {
  const { page, clicks } = fixture(
    button => row('Fixture group archive', button('partial', { title: 'Edit' })),
    button => element('div', { role: 'row' }, [groupName, button('outside-cell', { title: 'Edit' })]),
  );

  await assert.rejects(clickGridRowAction(page, groupName, 'Edit'), /exact name cell/);
  assert.deepEqual(clicks, []);
});

test('rejects duplicate exact name cells', async () => {
  const { page, clicks } = fixture(
    button => row(groupName, button('first', { title: 'Delete' })),
    button => row(groupName, button('second', { title: 'Delete' })),
  );

  await assert.rejects(clickGridRowAction(page, groupName, 'Delete'), /exact name cell/);
  assert.deepEqual(clicks, []);
});

test('rejects unlabeled actions even when buttons exist at the old fallback positions', async () => {
  const { page, clicks } = fixture(button => row(groupName, button('first'), button('second')));

  for (const action of ['Edit', 'Delete']) {
    await assert.rejects(clickGridRowAction(page, groupName, action), /unique.*action/);
  }
  assert.deepEqual(clicks, []);
});

test('rejects duplicate action labels across title and aria-label', async () => {
  const { page, clicks } = fixture(button => row(groupName,
    button('first', { title: 'Edit' }), button('second', { 'aria-label': 'Edit' })));

  await assert.rejects(clickGridRowAction(page, groupName, 'Edit'), /unique.*action/);
  assert.deepEqual(clicks, []);
});

test('rejects a button with conflicting action labels', async () => {
  const { page, clicks } = fixture(button => row(groupName,
    button('conflict', { title: 'Edit', 'aria-label': 'Delete' })));

  await assert.rejects(clickGridRowAction(page, groupName, 'Edit'), /Conflicting labels/);
  assert.deepEqual(clicks, []);
});
