import { chromium } from 'playwright';

(async () => {
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext({
    viewport: { width: 390, height: 844 }, // iPhone 14 dimensions
  });
  const page = await context.newPage();

  // Capture console logs
  page.on('console', msg => {
    if (msg.type() === 'error') {
      console.log('[CONSOLE ERROR]:', msg.text());
    }
  });

  // Capture page errors
  page.on('pageerror', error => {
    console.log('[PAGE ERROR]:', error.message);
  });

  console.log('🌐 Navigating to BRO app...');
  await page.goto('https://bro.omixsystems.store/app', { waitUntil: 'networkidle', timeout: 30000 });

  // Wait for Flutter to load
  console.log('⏳ Waiting for Flutter to initialize...');
  await page.waitForTimeout(5000);

  // Take screenshot of initial state
  await page.screenshot({ path: 'test_output/01_initial.png', fullPage: true });
  console.log('📸 Screenshot saved: 01_initial.png');

  // Check what's on the page
  const html = await page.content();
  
  // Look for any visible text
  const bodyText = await page.locator('body').innerText().catch(() => '');
  console.log('📝 Page content preview:', bodyText.substring(0, 500));

  // Check for Flutter view
  const flutterView = await page.locator('flutter-view, [id^="flutter_"], canvas').count();
  console.log('🎯 Flutter elements found:', flutterView);

  // Check for any buttons or input fields
  const buttons = await page.locator('button').count();
  const inputs = await page.locator('input').count();
  console.log('🔘 Buttons found:', buttons);
  console.log('📝 Input fields found:', inputs);

  // Wait more for app to fully load
  await page.waitForTimeout(5000);
  await page.screenshot({ path: 'test_output/02_after_wait.png', fullPage: true });
  console.log('📸 Screenshot saved: 02_after_wait.png');

  // Try to see what elements are interactable
  const allInteractable = await page.locator('button, input, [role="button"], a').all();
  console.log('\n🔗 Interactable elements:');
  for (const el of allInteractable.slice(0, 20)) {
    const tag = await el.evaluate(e => e.tagName);
    const text = await el.innerText().catch(() => '');
    const role = await el.getAttribute('role').catch(() => '');
    const aria = await el.getAttribute('aria-label').catch(() => '');
    if (text || aria) {
      console.log(`  - <${tag}> ${text || aria} (role: ${role || 'none'})`);
    }
  }

  await browser.close();
  console.log('\n✅ Initial exploration complete!');
})();
