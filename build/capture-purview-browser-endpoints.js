const fs = require('fs');
const path = require('path');

const BROWSER_LAUNCH_TIMEOUT_MS = 30000;
const ROUTE_NAVIGATION_TIMEOUT_MS = 30000;
const DEFAULT_REPLAY_TIMEOUT_MS = 20000;
const CAPTURE_OVERHEAD_MS = 10000;
const MUTATION_TIMEOUT_MS = 600000;

function routeWaitMs(route) {
  return route.WaitMs || 2000;
}

function replayTimeoutMs({ TimeoutMs }) {
  return Number.isInteger(TimeoutMs) && TimeoutMs > 0 && TimeoutMs <= 2147483647
    ? TimeoutMs
    : DEFAULT_REPLAY_TIMEOUT_MS;
}

function getCaptureTimeoutMs({ capturePlan, discoveryPlan, includeMutationFlows }) {
  const navigationMs = (discoveryPlan.Routes || []).reduce(
    (total, route) => total + ROUTE_NAVIGATION_TIMEOUT_MS + routeWaitMs(route), 0,
  );
  const replayMs = Object.values(capturePlan.Requests || {}).flat().reduce(
    (total, request) => total + replayTimeoutMs(request), 0,
  );
  const mutationMs = includeMutationFlows && capturePlan.MutationFlows?.length ? MUTATION_TIMEOUT_MS : 0;
  return BROWSER_LAUNCH_TIMEOUT_MS + CAPTURE_OVERHEAD_MS
    + navigationMs + replayMs + mutationMs;
}

async function launchCaptureProfile(chromium, userDataDir, options) {
  try {
    return await chromium.launchPersistentContext(userDataDir, options);
  } catch (error) {
    // Match Playwright's explicit Chromium singleton diagnostic on the first line.
    // Later lines may contain paths, arguments, and unrelated browser logs.
    const summary = typeof error?.message === 'string' ? error.message.split(/\r?\n/, 1)[0] : '';
    if (summary === 'browserType.launchPersistentContext: Failed to create a ProcessSingleton for your profile directory. This usually means that the profile is already in use by another instance of Chromium.') {
      throw new Error('PURVIEW_CAPTURE_PROFILE_LOCK: Chromium could not acquire the capture profile lock. Close the browser using the user data directory and retry, or use another dedicated capture profile. Leave lock files in place.');
    }
    throw error;
  }
}

function readJson(filePath) {
  return JSON.parse(fs.readFileSync(filePath, 'utf8'));
}

function ensureParentDirectory(filePath) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
}

function shouldTrackRequest(urlString, portalHost, trackedPrefixes) {
  try {
    const url = new URL(urlString);
    return trackedPrefixes.some((prefix) => {
      if (prefix.startsWith('http://') || prefix.startsWith('https://')) {
        return urlString.startsWith(prefix);
      }

      return url.host === portalHost && url.pathname.startsWith(prefix);
    });
  } catch {
    return false;
  }
}

function shouldTrackMutationRequest(urlString, portalHost) {
  try {
    const url = new URL(urlString);
    const path = url.pathname.toLowerCase();
    return url.host === portalHost
      && (path.includes('/apiproxy/admin/') || path.includes('/apiproxy/di/find/policyconfig'));
  } catch {
    return false;
  }
}

async function dismissStartupDialogs(page) {
  await page.evaluate(() => {
    for (const element of Array.from(document.querySelectorAll('[role="dialog"], .fui-DialogSurface__backdrop, [data-is-focus-trap-zone="true"]'))) {
      const text = (element.textContent || '').replace(/\s+/g, ' ').trim();
      if (!text
        || /Welcome to the new Microsoft Purview portal|Switch back to the classic portal/i.test(text)
        || element.classList.contains('fui-DialogSurface__backdrop')) {
        element.remove();
      }
    }

    document.body.style.overflow = 'auto';
  });
}

// Share the contract between Playwright's selector and the browser's dispatch guard.
function createMutationGridActionEngine(guardSelector) {
  const gridSelector = '[role="grid"]';
  const rowSelector = '[role="row"]';
  const rowgroupBoundary = '[role~="rowgroup"], thead, tbody, tfoot';
  const rowBoundary = '[role~="grid"], [role~="row"], tr';
  const cellBoundary = '[role~="gridcell"], [role~="cell"], [role~="columnheader"], [role~="rowheader"], td, th';
  const ownershipBoundary = `${rowBoundary}, ${cellBoundary}`;
  const cellOwnershipBoundary = `${ownershipBoundary}, ${rowgroupBoundary}`;

  function queryAll(root, selector) {
    const { sectionLabel, groupName, actionTitle } = JSON.parse(decodeURIComponent(selector));
    const grids = Array.from(root.querySelectorAll(gridSelector)).filter(
      grid => !grid.hasAttribute('aria-labelledby') && grid.getAttribute('aria-label') === sectionLabel
    );
    if (grids.length > 1) {
      throw new Error('Ambiguous mutation grid.');
    }
    const [grid] = grids;
    if (!grid) {
      return [];
    }

    // Rowgroups can wrap grid rows. Within a row, only layout wrappers can wrap cells.
    function owningRow(element, allowActionCell = false) {
      let owner = element.parentElement?.closest(cellOwnershipBoundary);
      if (allowActionCell && owner?.matches(cellBoundary)) {
        owner = owner.parentElement?.closest(cellOwnershipBoundary);
      }
      return owner?.matches(rowSelector) && owner.parentElement?.closest(ownershipBoundary) === grid ? owner : null;
    }
    const inGrid = selector => Array.from(grid.querySelectorAll(selector)).filter(element => owningRow(element));
    const headers = inGrid('[role="columnheader"]');
    const nameHeaders = headers.filter(header => /^(?:group )?name$/i.test(header.textContent.trim()));
    const [nameHeader] = nameHeaders;
    const nameIndex = nameHeader?.getAttribute('aria-colindex');
    if (nameHeaders.length !== 1 || !/^[1-9][0-9]*$/.test(nameIndex ?? '')
      || headers.some(header => header !== nameHeader && header.getAttribute('aria-colindex') === nameIndex)
      || !isSingleColumn(nameHeader) || nameHeader.querySelector(cellOwnershipBoundary)) {
      throw new Error('Unable to identify a unique name column in the mutation grid.');
    }

    const nameCells = inGrid('[role="gridcell"]').filter(cell => cell.getAttribute('aria-colindex') === nameIndex);
    const matches = nameCells.filter(cell => cell.textContent.trim() === groupName);
    if (matches.length > 1) {
      throw new Error('Ambiguous exact name cell in the mutation grid.');
    }
    const [cell] = matches;
    if (!cell) {
      return [];
    }

    const row = owningRow(cell);
    if (!isSingleColumn(cell) || cell.querySelector(cellOwnershipBoundary)
      || nameCells.some(other => other !== cell && owningRow(other) === row)) {
      throw new Error('Ambiguous name column in the matching row.');
    }

    const buttons = Array.from(row.querySelectorAll('button')).filter(
      button => owningRow(button, true) === row
        && (button.getAttribute('title') === actionTitle || button.getAttribute('aria-label') === actionTitle)
    );
    if (buttons.length > 1) {
      throw new Error('Ambiguous action in the matching row.');
    }
    const [button] = buttons;
    const title = button?.getAttribute('title');
    const label = button?.getAttribute('aria-label');
    if (title && label && title !== label) {
      throw new Error('Conflicting labels on the matching action.');
    }
    return buttons;
  }

  function isSingleColumn(element) {
    const span = element.getAttribute('aria-colspan');
    return span === null || span === '1';
  }

  if (guardSelector !== undefined) {
    const [expectedButton] = queryAll(document, guardSelector);
    if (!expectedButton) {
      throw new Error('The mutation grid action disappeared after the trial click.');
    }
    const inputEvents = ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click'];
    const listeners = new AbortController();
    let blocked = false;
    let dispatched = false;

    // Playwright can keep the same element while scrolling and retrying hit tests.
    function guard(event) {
      try {
        const [currentButton] = queryAll(document, guardSelector);
        if (!blocked && currentButton === expectedButton && event.composedPath().includes(expectedButton)) {
          dispatched = dispatched || event.type === 'click';
          return;
        }
      } catch {
        // An ambiguous contract is also unsafe to dispatch.
      }
      blocked = true;
      event.preventDefault();
      event.stopImmediatePropagation();
    }

    for (const type of inputEvents) {
      window.addEventListener(type, guard, { capture: true, signal: listeners.signal });
    }
    return {
      stop() {
        listeners.abort();
        return dispatched && !blocked;
      },
    };
  }

  return {
    query: (root, selector) => queryAll(root, selector)[0] ?? null,
    queryAll,
  };
}

async function registerMutationGridActionSelector(selectors) {
  await selectors.register('purview_mutation_action', createMutationGridActionEngine, { contentScript: true });
}

async function clickGridRowAction(page, sectionLabel, groupName, actionTitle, timeout = 5000) {
  const selector = encodeURIComponent(JSON.stringify({ sectionLabel, groupName, actionTitle })).replace(/'/g, '%27');
  const action = page.locator(`purview_mutation_action=${selector}`);
  const deadline = performance.now() + timeout;
  await action.click({ trial: true, timeout });
  const guard = await page.evaluateHandle(createMutationGridActionEngine, selector);
  let dispatched;
  try {
    const remaining = Math.floor(deadline - performance.now());
    if (remaining <= 0) {
      throw new Error('Timed out before dispatching the mutation grid action.');
    }
    await action.click({ timeout: remaining });
  } finally {
    try {
      dispatched = await guard.evaluate(guard => guard.stop()).catch(() => false);
    } finally {
      await guard.dispose();
    }
  }
  if (!dispatched) {
    throw new Error('The mutation grid action changed before click dispatch.');
  }
}

async function confirmDeleteIfPrompted(page) {
  const confirmDialog = page.locator('[role="dialog"]').filter({ has: page.getByRole('button', { name: /^Delete$/i }) }).last();
  if (await confirmDialog.count()) {
    const deleteButton = confirmDialog.getByRole('button', { name: /^Delete$/i }).last();
    if (await deleteButton.isVisible().catch(() => false)) {
      await deleteButton.click();
    }
  }
}

function captureMutationResponse(response) {
  const request = response.request();
  const headers = response.headers();
  const correlationHeaders = {};
  for (const name of ['request-id', 'x-ms-request-id', 'x-ms-correlation-id', 'x-ms-correlation-request-id']) {
    if (headers[name]) {
      correlationHeaders[name] = headers[name];
    }
  }

  const event = {
    url: response.url(),
    method: request.method(),
    status: response.status(),
    requestHeaderNames: Object.keys(request.headers()).sort(),
    requestBody: request.postData() || null,
    correlationHeaders,
    responseBodyPreview: null,
  };
  // A body can fail or stall after the response headers have arrived.
  void (async () => {
    try {
      event.responseBodyPreview = (await response.text()).slice(0, 4000);
    } catch {
      // The HTTP receipt is still available.
    }
  })();
  return event;
}

async function collectMutationStepResult({ page, mutationEvents, startIndex, action, groupName }) {
  await page.waitForTimeout(6000);
  const bodyText = await page.locator('body').innerText().catch(() => '');
  return {
    action,
    groupName,
    groupPresent: bodyText.includes(groupName),
    // Freeze the available previews at the end of this step.
    events: mutationEvents.slice(startIndex).map(event => ({ ...event })),
  };
}

function createMutationValue(prefix, suffix = '') {
  const seed = `${Date.now()}${Math.floor(Math.random() * 1000)}`;
  const baseValue = `${prefix}${seed}`.replace(/[^a-zA-Z0-9-]/g, '');
  return `${baseValue}${suffix}`;
}

async function addFileExtensionToDialog(page, dialog, extensionValue) {
  await dialog.getByRole('textbox', { name: 'File extension', exact: true }).fill(extensionValue);
  await dialog.getByRole('button', { name: 'Add', exact: true }).click();
  await page.waitForTimeout(600);
}

async function addPrinterToDialog(page, dialog, flow, aliasValue, printerName) {
  await dialog.getByRole('menuitem', { name: flow.addMenuItem, exact: true }).click();
  await page.waitForTimeout(1200);
  const addDialog = page.locator(`[role="dialog"][aria-label="${flow.addDialogLabel}"]`);
  await addDialog.getByLabel('Alias', { exact: true }).fill(aliasValue);
  await addDialog.locator('input[type="checkbox"]').first().check({ force: true });
  await addDialog.getByLabel('Friendly printer name', { exact: true }).fill(printerName);
  await addDialog.getByRole('button', { name: 'Add', exact: true }).click();
  await page.waitForTimeout(600);
}

async function addRemovableMediaToDialog(page, dialog, flow, aliasValue, serialValue) {
  await dialog.getByRole('menuitem', { name: flow.addMenuItem, exact: true }).click();
  await page.waitForTimeout(1200);
  const addDialog = page.locator(`[role="dialog"][aria-label="${flow.addDialogLabel}"]`);
  await addDialog.locator('input[type="text"]').first().fill(aliasValue);
  await addDialog.locator('[role="combobox"]').first().click();
  await page.waitForTimeout(500);
  await page.getByRole('option', { name: flow.deviceTypeOption || 'Removable USB', exact: true }).click();
  await addDialog.locator('input[type="checkbox"]').nth(3).check({ force: true });
  await addDialog.getByLabel('Serial number ID', { exact: true }).fill(serialValue);
  await addDialog.getByRole('button', { name: 'Add', exact: true }).click();
  await page.waitForTimeout(600);
}

async function submitMutationCreate(dialog, outputPath, sectionLabel, groupName) {
  const receiptPath = `${outputPath}.recovery.jsonl`;
  ensureParentDirectory(receiptPath);
  const receipt = fs.openSync(receiptPath, 'a', 0o600);
  try {
    fs.writeFileSync(receipt, JSON.stringify({ groupName, sectionLabel }) + '\n');
    fs.fsyncSync(receipt);
  } finally {
    fs.closeSync(receipt);
  }
  await dialog.getByRole('button', { name: 'Save', exact: true }).click();
}

async function executeFileExtensionGroupFlow({ page, flow, portalHost, mutationEvents, outputPath }) {
  const createdName = `${flow.groupNamePrefix || 'Copilot FileExt'} ${Date.now()}`;
  const extensionValue = createMutationValue(flow.itemValuePrefix || 'copilotui').toLowerCase();
  const extensionEditValue = createMutationValue(flow.itemValuePrefix || 'copilotui', 'edit').toLowerCase();

  await page.goto(flow.entryUri || flow.EntryUri || `https://${portalHost}/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings`, {
    waitUntil: 'domcontentloaded'
  });
  await page.waitForTimeout(15000);
  await dismissStartupDialogs(page);
  await page.locator(`[role="button"][aria-label="${flow.sectionLabel}"]`).first().click();
  await page.waitForTimeout(1200);

  let marker = mutationEvents.length;
  await page.getByRole('menuitem', { name: flow.createMenuItem, exact: true }).click();
  await page.waitForTimeout(1200);
  let dialog = page.locator(`[role="dialog"][aria-label="${flow.createDialogLabel}"]`);
  await dialog.getByLabel('Group name', { exact: true }).fill(createdName);
  await addFileExtensionToDialog(page, dialog, extensionValue);
  await submitMutationCreate(dialog, outputPath, flow.sectionLabel, createdName);
  const createResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'create', groupName: createdName });

  marker = mutationEvents.length;
  await clickGridRowAction(page, flow.sectionLabel, createdName, 'Edit');
  await page.waitForTimeout(1200);
  dialog = page.locator(`[role="dialog"][aria-label="${flow.editDialogLabel}"]`);
  await addFileExtensionToDialog(page, dialog, extensionEditValue);
  await dialog.getByRole('button', { name: 'Save', exact: true }).click();
  const editResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'edit', groupName: createdName });

  marker = mutationEvents.length;
  await clickGridRowAction(page, flow.sectionLabel, createdName, 'Delete');
  await confirmDeleteIfPrompted(page);
  const deleteResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'delete', groupName: createdName });

  return {
    name: flow.name,
    flowType: flow.flowType,
    createdName,
    steps: [createResult, editResult, deleteResult],
  };
}

async function executePrinterGroupFlow({ page, flow, portalHost, mutationEvents, outputPath }) {
  const createdName = `${flow.groupNamePrefix || 'Copilot Printer'} ${Date.now()}`;
  const aliasValue = createMutationValue(flow.aliasPrefix || 'CopilotPrinter');
  const printerName = `${flow.printerNamePrefix || 'Copilot Friendly Printer'} ${Date.now()}`;
  const editAliasValue = createMutationValue(flow.aliasPrefix || 'CopilotPrinterEdit');
  const editPrinterName = `${flow.printerNamePrefix || 'Copilot Friendly Printer'} Edit ${Date.now()}`;

  await page.goto(flow.entryUri || flow.EntryUri || `https://${portalHost}/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings`, {
    waitUntil: 'domcontentloaded'
  });
  await page.waitForTimeout(15000);
  await dismissStartupDialogs(page);
  await page.locator(`[role="button"][aria-label="${flow.sectionLabel}"]`).first().click();
  await page.waitForTimeout(1200);

  let marker = mutationEvents.length;
  await page.getByRole('menuitem', { name: flow.createMenuItem, exact: true }).click();
  await page.waitForTimeout(1200);
  let dialog = page.locator(`[role="dialog"][aria-label="${flow.createDialogLabel}"]`);
  await dialog.getByLabel('Group name', { exact: true }).fill(createdName);
  await addPrinterToDialog(page, dialog, flow, aliasValue, printerName);
  await submitMutationCreate(dialog, outputPath, flow.sectionLabel, createdName);
  const createResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'create', groupName: createdName });

  marker = mutationEvents.length;
  await clickGridRowAction(page, flow.sectionLabel, createdName, 'Edit');
  await page.waitForTimeout(1200);
  dialog = page.locator(`[role="dialog"][aria-label="${flow.editDialogLabel}"]`);
  await addPrinterToDialog(page, dialog, flow, editAliasValue, editPrinterName);
  await dialog.getByRole('button', { name: 'Save', exact: true }).click();
  const editResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'edit', groupName: createdName });

  marker = mutationEvents.length;
  await clickGridRowAction(page, flow.sectionLabel, createdName, 'Delete');
  await confirmDeleteIfPrompted(page);
  const deleteResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'delete', groupName: createdName });

  return {
    name: flow.name,
    flowType: flow.flowType,
    createdName,
    steps: [createResult, editResult, deleteResult],
  };
}

async function executeRemovableMediaGroupFlow({ page, flow, portalHost, mutationEvents, outputPath }) {
  const createdName = `${flow.groupNamePrefix || 'Copilot USB'} ${Date.now()}`;
  const aliasValue = `${flow.aliasPrefix || 'Copilot USB'} ${Date.now()}`;
  const serialValue = createMutationValue(flow.serialNumberPrefix || 'COPILOT-USB');
  const editAliasValue = `${flow.aliasPrefix || 'Copilot USB'} Edit ${Date.now()}`;
  const editSerialValue = createMutationValue(flow.serialNumberPrefix || 'COPILOT-USB-EDIT');

  await page.goto(flow.entryUri || flow.EntryUri || `https://${portalHost}/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings`, {
    waitUntil: 'domcontentloaded'
  });
  await page.waitForTimeout(15000);
  await dismissStartupDialogs(page);
  await page.locator(`[role="button"][aria-label="${flow.sectionLabel}"]`).first().click();
  await page.waitForTimeout(1200);

  let marker = mutationEvents.length;
  await page.getByRole('menuitem', { name: flow.createMenuItem, exact: true }).click();
  await page.waitForTimeout(1200);
  let dialog = page.locator(`[role="dialog"][aria-label="${flow.createDialogLabel}"]`);
  await dialog.getByLabel('Group name', { exact: true }).fill(createdName);
  await addRemovableMediaToDialog(page, dialog, flow, aliasValue, serialValue);
  await submitMutationCreate(dialog, outputPath, flow.sectionLabel, createdName);
  const createResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'create', groupName: createdName });

  marker = mutationEvents.length;
  await clickGridRowAction(page, flow.sectionLabel, createdName, 'Edit');
  await page.waitForTimeout(1200);
  dialog = page.locator(`[role="dialog"][aria-label="${flow.editDialogLabel}"]`);
  await addRemovableMediaToDialog(page, dialog, flow, editAliasValue, editSerialValue);
  await dialog.getByRole('button', { name: 'Save', exact: true }).click();
  const editResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'edit', groupName: createdName });

  marker = mutationEvents.length;
  await clickGridRowAction(page, flow.sectionLabel, createdName, 'Delete');
  await confirmDeleteIfPrompted(page);
  const deleteResult = await collectMutationStepResult({ page, mutationEvents, startIndex: marker, action: 'delete', groupName: createdName });

  return {
    name: flow.name,
    flowType: flow.flowType,
    createdName,
    steps: [createResult, editResult, deleteResult],
  };
}

async function executeMutationFlow({ page, flow, portalHost, mutationEvents, outputPath }) {
  switch (flow.flowType) {
    case 'FileExtensionGroup':
      return executeFileExtensionGroupFlow({ page, flow, portalHost, mutationEvents, outputPath });
    case 'PrinterGroup':
      return executePrinterGroupFlow({ page, flow, portalHost, mutationEvents, outputPath });
    case 'RemovableMediaGroup':
      return executeRemovableMediaGroupFlow({ page, flow, portalHost, mutationEvents, outputPath });
    default:
      throw new Error(`Unsupported Purview mutation flow type '${flow.flowType}'.`);
  }
}

async function selectPersistentCapturePage(context, portalOrigin) {
  const expectedOrigin = new URL(portalOrigin).origin;
  const portalPages = context.pages().filter(page => {
    if (page.isClosed()) {
      return false;
    }

    try {
      const url = new URL(page.url());
      return url.protocol === 'https:' && url.origin === expectedOrigin;
    } catch {
      return false;
    }
  });

  if (portalPages.length > 1) {
    throw new Error('PURVIEW_CAPTURE_AMBIGUOUS_PORTAL_TABS: Leave at most one Purview portal tab open in the capture profile and retry.');
  }

  return portalPages[0] || await context.newPage();
}

function loadCaptureInputs() {
  const capturePlanPath = process.env.PURVIEW_CAPTURE_PLAN;
  const discoveryPlanPath = process.env.PURVIEW_DISCOVERY_PLAN;
  const outputPath = process.env.PURVIEW_CAPTURE_OUTPUT;

  if (!capturePlanPath || !discoveryPlanPath || !outputPath) {
    throw new Error('Missing one or more required Purview Playwright environment variables.');
  }

  return {
    capturePlan: readJson(capturePlanPath),
    discoveryPlan: readJson(discoveryPlanPath),
    outputPath,
    includeMutationFlows: process.env.PURVIEW_CAPTURE_INCLUDE_MUTATIONS === '1',
  };
}

async function runPurviewBrowserCapture({ page, context }, inputs = loadCaptureInputs()) {
  const { capturePlan, discoveryPlan, outputPath, includeMutationFlows } = inputs;
  const portalHost = capturePlan.PortalHost || discoveryPlan.PortalHost || 'purview.microsoft.com';
  const portalOrigin = `https://${portalHost}`;
  page = page || await selectPersistentCapturePage(context, portalOrigin);
  const trackedPrefixes = discoveryPlan.TrackedPrefixes || ['/api/', '/apiproxy/'];
  const mutationFlows = capturePlan.MutationFlows || [];
  const observedNetwork = [];
  const mutationEvents = [];
  page.on('response', (response) => {
    if (!shouldTrackRequest(response.url(), portalHost, trackedPrefixes)) {
      if (!includeMutationFlows || !shouldTrackMutationRequest(response.url(), portalHost)) {
        return;
      }
    }

    observedNetwork.push({
      url: response.url(),
      method: response.request().method(),
      status: response.status(),
      resourceType: response.request().resourceType(),
    });

    if (!includeMutationFlows || !shouldTrackMutationRequest(response.url(), portalHost)) {
      return;
    }

    mutationEvents.push(captureMutationResponse(response));
  });

  const visitedRoutes = [];
  for (const route of discoveryPlan.Routes || []) {
    const navigationTarget = new URL(route.Route || '/', route.EntryUri || `${portalOrigin}/`).toString();
    await page.goto(navigationTarget, { waitUntil: 'domcontentloaded', timeout: ROUTE_NAVIGATION_TIMEOUT_MS });
    await page.waitForTimeout(routeWaitMs(route));
    visitedRoutes.push({
      name: route.Name,
      url: navigationTarget,
    });
  }

  const executedRequests = [];
  const requestGroups = capturePlan.Requests || {};
  for (const [groupName, requests] of Object.entries(requestGroups)) {
    for (const request of requests) {
      const requestResult = await page.evaluate(async ({ baseUrl, requestDefinition, timeoutMs }) => {
        // Share one deadline across token acquisition, replay, and response body reads.
        const signal = AbortSignal.timeout(timeoutMs);
        const serviceTokenCache = window.__purviewServiceTokenCache || {};
        window.__purviewServiceTokenCache = serviceTokenCache;
        const targetUrl = /^https?:\/\//i.test(requestDefinition.Path)
          ? requestDefinition.Path
          : new URL(requestDefinition.Path, baseUrl).toString();
        const headers = Object.assign({}, requestDefinition.Headers || {});
        const xsrfCookie = (document.cookie || '')
          .split('; ')
          .find((entry) => entry.startsWith('XSRF-TOKEN='));
        const targetHost = new URL(targetUrl).host;
        const isPortalOrigin = targetHost === new URL(baseUrl).host;
        if (isPortalOrigin && !headers['x-xsrf-token'] && xsrfCookie) {
          headers['x-xsrf-token'] = decodeURIComponent(xsrfCookie.split('=').slice(1).join('='));
        }
        if (!headers['request-id']) {
          headers['request-id'] = `|${crypto.randomUUID().replace(/-/g, '')}.${crypto.randomUUID().replace(/-/g, '')}`;
        }
        if (!headers.Accept) {
          headers.Accept = 'application/json, text/plain, */*';
        }

        if (!isPortalOrigin) {
          const resource = requestDefinition.Resource || `${new URL(targetUrl).origin}/`;
          const serviceType = requestDefinition.ServiceType;
          const cacheKey = `${resource}|${serviceType || ''}`;
          if (!serviceTokenCache[cacheKey]) {
            const tokenEndpoint = new URL('/api/Auth/getToken', baseUrl);
            tokenEndpoint.searchParams.set('resource', resource);
            if (serviceType) {
              tokenEndpoint.searchParams.set('serviceType', serviceType);
            }

            const tokenResponse = await fetch(tokenEndpoint.toString(), {
              method: 'GET',
              credentials: 'include',
              signal,
              headers: {
                Accept: 'application/json, text/plain, */*',
                'x-xsrf-token': headers['x-xsrf-token'] || (xsrfCookie ? decodeURIComponent(xsrfCookie.split('=').slice(1).join('=')) : '')
              }
            });

            if (!tokenResponse.ok) {
              throw new Error(`Unable to acquire Purview service token for ${resource}: ${tokenResponse.status}`);
            }

            const tokenPayload = await tokenResponse.json();
            serviceTokenCache[cacheKey] = tokenPayload.accessToken || tokenPayload.token || tokenPayload.access_token;
          }

          headers.Authorization = `Bearer ${serviceTokenCache[cacheKey]}`;
          if (requestDefinition.ServiceType && !headers['x-servicetype']) {
            headers['x-servicetype'] = requestDefinition.ServiceType;
          }
        }

        const init = {
          method: requestDefinition.Method || 'GET',
          headers,
          credentials: isPortalOrigin ? 'include' : 'omit',
          signal,
        };

        if (requestDefinition.Body !== undefined) {
          init.body = typeof requestDefinition.Body === 'string'
            ? requestDefinition.Body
            : JSON.stringify(requestDefinition.Body);
          if (!headers['Content-Type'] && requestDefinition.ContentType) {
            headers['Content-Type'] = requestDefinition.ContentType;
          }
          if (!headers['Content-Type']) {
            headers['Content-Type'] = 'application/json';
          }
        }

        const response = await fetch(targetUrl, init);
        const responseText = await response.text();
        return {
          url: response.url,
          status: response.status,
          ok: response.ok,
          contentType: response.headers.get('content-type'),
          bodyPreview: responseText.slice(0, 2000),
        };
      }, {
        baseUrl: portalOrigin,
        requestDefinition: request,
        timeoutMs: replayTimeoutMs(request),
      });

      executedRequests.push({
        groupName,
        planId: request.PlanId,
        name: request.Name,
        path: request.Path,
        method: request.Method,
        result: requestResult,
      });
    }
  }

  const executedMutations = [];
  if (includeMutationFlows) {
    for (const flow of mutationFlows) {
      executedMutations.push(await executeMutationFlow({
        page,
        flow,
        portalHost,
        mutationEvents,
        outputPath,
      }));
    }
  }

  ensureParentDirectory(outputPath);
  fs.writeFileSync(outputPath, JSON.stringify({
    generatedAt: new Date().toISOString(),
    portalHost,
    planIds: capturePlan.PlanIds || [],
    visitedRoutes,
    executedRequests,
    executedMutations,
    observedNetwork,
  }, null, 2));
}

module.exports = {
  BROWSER_LAUNCH_TIMEOUT_MS,
  captureMutationResponse,
  clickGridRowAction,
  collectMutationStepResult,
  getCaptureTimeoutMs,
  launchCaptureProfile,
  loadCaptureInputs,
  registerMutationGridActionSelector,
  runPurviewBrowserCapture,
};
