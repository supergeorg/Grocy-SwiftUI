# Grocy Mobile 4.0.0: detailed changelog

This is the complete list of changes from **Grocy Mobile 3.4.0** (App Store, September 2026, tag `3.4.0`) to **4.0.0** (build 57). It is written for people who want every detail and for coding agents that need to know what changed. The short release notes for the App Store are in [`Changelog_4.0.0.md`](Changelog_4.0.0.md). The highlights in the app's "What's New" screen are in `WhatsNew.releases["4.0"]` (`Grocy Mobile/Views/Onboarding/WhatsNew.swift`).

Version 3.5.0 was never released. Everything in [`Changelog_3.5.0.md`](Changelog_3.5.0.md) is part of 4.0.0. The same goes for the widgets, batteries and equipment items in `Changelog_3.4.0.md`: they were added to the repository after 3.4.0 shipped and are new in 4.0.0.

Numbers like (#225) are GitHub issues or pull requests of `supergeorg/Grocy-SwiftUI`.

## Contents

- [At a glance](#at-a-glance)
- [Requirements and compatibility](#requirements-and-compatibility)
- [Navigation and search](#navigation-and-search)
- [Calendar (formerly "Due")](#calendar-formerly-due)
- [Stock](#stock)
- [Quick Scan and scanners](#quick-scan-and-scanners)
- [Shopping list](#shopping-list)
- [Recipes](#recipes)
- [Cooking mode](#cooking-mode)
- [Recipe import](#recipe-import)
- [Apple Intelligence](#apple-intelligence)
- [Meal plan](#meal-plan)
- [Chores and tasks](#chores-and-tasks)
- [Batteries](#batteries)
- [Equipment](#equipment)
- [Master data, products and userfields](#master-data-products-and-userfields)
- [Users and permissions](#users-and-permissions)
- [Settings](#settings)
- [Reminders sync](#reminders-sync)
- [Siri and Shortcuts](#siri-and-shortcuts)
- [Widgets](#widgets)
- [Apple Watch](#apple-watch)
- [Mac](#mac)
- [Server connection, login and Home Assistant](#server-connection-login-and-home-assistant)
- [Onboarding, What's New and About](#onboarding-whats-new-and-about)
- [Design and consistency](#design-and-consistency)
- [Accessibility](#accessibility)
- [Error handling](#error-handling)
- [Performance](#performance)
- [Localization](#localization)
- [Privacy](#privacy)
- [Bug fixes](#bug-fixes)
- [For developers and agents](#for-developers-and-agents)
- [Contributors](#contributors)

## At a glance

- **New places:** calendar (the "Due" place, now with month, week and day views), meal plan, batteries, equipment, user management, global search.
- **New on iPhone:** three navigation styles (smart, own tabs, sidebar).
- **Recipes:** all ingredients with stock status, list and gallery layouts, import from websites, cooking mode with timers and hands-free voice control, preparation written or rewritten by Apple Intelligence.
- **New surfaces:** widgets for the shopping list, chores and tasks (Home Screen and Lock Screen), an Apple Watch app, Siri and Shortcuts actions, two-way Reminders sync.
- **Mac:** tables like Grocy's web app for overviews, journals and master data; journals, cooking mode, app log and About in windows of their own; settings with panes; ⌘R to reload.
- **Server:** Grocy 4.8.1 (4.8.0 and 4.7.1 are still supported), trusted self-signed certificates, a connection status that retries by itself.
- **Quality:** accessibility, error messages, performance and crash fixes across the app.

## Requirements and compatibility

- **Grocy 4.8.1, 4.8.0 and 4.7.1 are the supported server versions** (3.4.0 accepted 4.4.0 to 4.7.1). The login explains whether a server is outdated or newer than tested. After this update, logged-in users with another server version see a warning once per app and server version, after What's New. It never blocks the app, and demo mode is skipped.
- **With Grocy 4.8.0 or 4.8.1:** copy a shopping list, choose whether new products default to a best before or an expiration date, and open a product at a chosen location. Copying a product or recipe also copies its userfields (on 4.7.1, the app copies them itself). The app handles 4.8.0's changed due lists, where expired products no longer count as overdue.
- **iOS, iPadOS and macOS 26.6 or later** (3.4.0: 26.0). visionOS 26.6, watchOS 26.6.
- **Apple Watch app:** watchOS 26.6 or later, with an iPhone that runs Grocy Mobile.
- **Apple Intelligence** features need a device that supports it, with Apple Intelligence turned on. They can be turned off in the settings.
- The app's local cache is rebuilt on its own if it can't be migrated. A crash at launch after updating, caused by the stored purchase price type, is fixed (#291).
- Saved Siri shortcuts use the server's product and shopping list IDs, so they keep working across reinstalls.

## Navigation and search

### iPhone navigation styles

Choose the navigation in the app settings:

- **Smart** (default): Stock, Shopping list, Recipes, Calendar and Search.
- **Own tabs:** up to four places of your choice, in your order, plus Search. Tabs can be added, removed and moved right away, and their icons stay correct after changes.
- **Sidebar:** the sidebar navigation as a list.

Places that aren't tabs, and all master data, open from the settings button (its own toolbar group). The old "Household" page is gone. On iPhone Duo (and in regular width on any iPhone), the navigation, the selected place and the pushed screens stay the same when the device is opened or closed.

### Global search

- Finds stock, products, recipes and master data by name or by exact barcode.
- Stock results use the stock overview's own search rule, so they also match the parent product's name and leave out products hidden in the stock overview. A found parent product lists its child products.
- Results have the same context menus and swipe actions as the overviews: stock rows act like stock rows, recipe rows like recipe rows, and products that aren't in stock get the stock menu too.
- Available on iPhone (search tab), iPad (search tab) and Mac (search field in the sidebar, results in the detail; choosing a place ends the search).
- The search tab is never restored at launch, because selecting it activates the keyboard.

### Navigation everywhere

- Deep links from widgets reset the navigation stack and open their place from the top. Links to places that the server or the settings hide are ignored. Links opened during the login wait until the app is ready, and on the Mac they go to the open window.
- The app reopens where you left it, also after the system ended it: the iPad tab per window, the sidebar selection, and the places pushed on iPhone tabs.
- The calendar, chores, tasks, batteries and equipment are in the sidebar, the iPad tabs and the Mac's Go menu (with keyboard shortcuts). The calendar has its own sidebar section after equipment, like Grocy's web app.
- Developer mode is gone. Everything that was behind it is either finished and visible, or removed.

## Calendar (formerly "Due")

The "Due" place is now a calendar like Grocy's web calendar. Stored tab choices keep working (the place keeps its stored value `due`).

- **Next up** is the agenda of everything that needs attention: products that are expired, overdue, due today or due soon; chores, tasks and batteries that are overdue, due today or due soon; and the meal plan entries of today and the coming week that aren't done. Products below their minimum stock amount are no longer listed here (they're in the stock overview's filter).
  - Swipe actions per row (consume, track, complete, charge, mark a meal as done). Consuming everything needs a tap on the swipe button instead of a full swipe.
  - Collapsible sections. Each kind can be hidden in the calendar's menu or the app settings.
  - Filter capsules and rows colored per kind, in the calendar colors.
  - A badge on the tab counts what's expired, overdue or due today.
- **Month, week and day** show the same events as Grocy's web calendar: products in stock on their due date, open tasks, chores and batteries at their next estimated time, and the meal plan at its section's time. Needs the server's calendar feature. All-day events sit above the hours. The views grow with the text size.
- Events and Next up rows have the same context menu as in their own lists: meal plan entries (done, consume, shopping list, edit, delete), tasks (edit, delete), chores (open), batteries (charge, open, edit), products (stock actions). Tapping an event opens its product, chore, task, battery, recipe or meal plan day.
- **Colors** come from the Grocy user settings (`calendar_color_*`) and can be edited in the app. They're saved on the server, so the web calendar uses them too.
- **Add to Calendar:** subscribe to Grocy's iCal feed in Apple's Calendar app with one tap (`webcal://`), copy or share the link, or copy the events into a "Grocy" calendar on the device, kept up to date while the app runs. Copied events link back to the app.
- The week starts on the server's setting (`CALENDAR_FIRST_DAY_OF_WEEK`).

## Stock

### Stock overview

- Grouping by product group, parent product or default location shows the group names (3.4.0 showed IDs), sorted by name, ungrouped products last.
- New filter for products that are on a shopping list.
- A message says when the filters hide every product (#253).
- "Show all out of stock products" (Grocy user setting) shows empty rows for every active product.
- **List row fields** (stock settings): choose which facts the rows show (picture, due date, product group, parent product, location, store, min. stock amount, last purchased, value, last and average price, energy, description, userfields), with a live preview of an example product that has every fact. Facts the server turns off have no switch.
- The rows show what the Mac table shows as columns, in one compact details line.
- A subtitle shows the number of products and the total value.
- On iPhone, Purchase, Consume, Transfer and Inventory are in one "Stock actions" menu. Their sheets zoom out of the toolbar button. iPad and Mac keep the row of buttons.
- A full trailing swipe no longer consumes the whole stock (#225). The quick open amount opens from the swipe action.

### Product overview

Reworked like Grocy's product card:

- Sections for the product (picture, name, product group, description converted from HTML and expandable), its stock (amount with opened and sub product amounts, value, default location), links to stock entries, stock journal and recipes with the product, history (last purchased, last used, last and average price), statistics (average shelf life, spoil rate) and the **price history** as a chart per store with a trendline, plus a list.
- Edit from the toolbar; Purchase, Consume, Transfer, Inventory and Add to shopping list from the bottom bar (the window toolbar on the Mac). The overview reloads after each action.
- Respects the server's feature flags. Opens from master data too.

### Stock entries

- Edit an entry's purchased date and opened state.
- Context menu on each entry, like Grocy's web app: consume, consume as spoiled, mark as open, purchase, transfer, inventory, add to shopping list, recipes with the product, product overview, stock journal and its summary, edit product, print the label.
- The due status is calculated by day and uses the whole due-soon range.
- The purchased date is shown on purchase and inventory when set.
- Opening a stock entry from the calendar no longer freezes the app or loops.

### Stock actions (purchase, consume, open, transfer, inventory)

- **Unit conversions work like in Grocy:** conversions are chained, work in both directions, prefer the product's own conversions and ignore other products' (#212, #186, #121, #40, #192). The unit picker lists each convertible unit once. Consume checks the converted amount against the stock.
- The purchase unit price is converted to the stock unit.
- A scanned barcode's amount and unit are kept in consume and purchase (#257).
- "Disable own stock" products can be used outside purchase, inventory and transfer (#230).
- Products with "Can't be opened" don't offer opening.
- The product option "Default purchase price type" is supported.
- Every consume (form, quick consume, consume all, spoiled, stock entry, calendar, meal plan, Siri) applies the "add products below min. stock to the shopping list" setting afterwards, like Grocy's web app. If that step fails, the app says so and the consume stays booked.
- The consume form no longer reports a failure when adding to the shopping list worked.
- The transfer form is filled in from a stock entry's Grocycode.
- Due dates are sent in the Gregorian calendar with a POSIX locale, so devices set to another calendar send the right year.
- Clear buttons in the chore and battery tracking forms.
- The stock forms show the stock entry label fields when label printing is on, and new products use the label preset (#194).

### Journals

- **Stock journal summary**, like Grocy's: booked amounts per product, transaction type and user, from entries that aren't undone, with search and filters. Opens from the stock journal and, for one product, from the stock overview rows and stock entries.
- The stock journal is a sheet apart from the stock actions on iOS.

## Quick Scan and scanners

- Quick Scan opens in a sheet from the iPhone search tab (as a full-width button above the search field), or in place from the iPad tabs and the sidebar. Clearer toolbar; the close button is in the corner.
- Quick Scan remembers the last choices until the app quits: the store of the last purchase, and the location, due date and price of the product's last purchase, the last consume location. "Forget last choices" in the mode menu clears them.
- The legacy scanner was removed. Every scanner uses VisionKit.
- **Haptic feedback** when a code is detected, once per detection.
- The barcode scanner zooms in on cameras that can't focus close up (#204).
- The due date scanner has a Close button. The Mac doesn't show a due date scanner button.
- Quick Scan only fails for its own data and always keeps its Close button.

## Shopping list

- Amounts are shown and edited in the item's own unit (#114). Items can have an amount of 0.
- The list's notes (Grocy's rich-text list description) are shown at the end of the list, as plain text. Saving a list in the app never overwrites the web's formatting.
- "Add all to stock": one purchase form per item.
- Rows show more facts: below min. stock, product group, default store, last price (total and per unit), barcodes.
- "Round up amounts" (Grocy user setting) in the list and the widget.
- The auto reload setting applies right away (#112).
- A check-off that fails is unchecked again, with a message.
- Two-way Reminders sync, see [Reminders sync](#reminders-sync).
- **Print**, like Grocy's print view: with or without the header (list name and time of printing), grouped by product group or not, as a table or as a checklist, with the list's notes. The options are Grocy's user settings, shared with the web app. With Grocy's thermal printer, the list can also be printed there.

## Recipes

- The overview shows **all ingredients** with their stock status and amounts in their own unit, in a **list or gallery** layout.
- Context menu: edit, add to meal plan, copy, delete. On the Mac: Edit with ⌘E.
- Faster HTML preview of the preparation; scrolling over it scrolls the recipe.
- Optional ingredient checkboxes (Grocy user setting), shared with the cooking mode's mise en place.
- Optional grouping of ingredients by product group (Grocy user setting).
- Included recipes can be saved.
- **Print** a recipe, like Grocy's print view: picture, servings, energy, costs, ingredients by group and the preparation, then each included recipe on a page of its own.
- The **preparation editor** now works on the Mac, with its modes and formatting bar.
- **Split into steps:** turns a preparation written as paragraphs (for example in Grocy's web app) into the step format the cooking mode uses. Headings become sections, leading numbers are dropped, plain text is split at line breaks. Can be undone until the recipe is saved.
- Picture upload shares one path with products.
- Clear states for a failed load, an empty list, a filter that hides everything and an empty search.

## Cooking mode

- **Start cooking** on a recipe opens the cooking mode: full screen on iOS, a window of its own on the Mac (one per recipe).
- **Mise en place:** a checklist of the ingredients for the chosen servings, grouped like the recipe, with progress.
- **One page per step**, in large type, with the ingredients the step mentions. Ingredients in the text are marked; tap or hover for the amount. Arrow keys turn the pages. Step text stays selectable on the Mac.
- **Timers:** times in a step ("5 minutes", "1 hour 30 minutes", "20–25 min", "eine halbe Stunde") are marked and offered as buttons. Running timers float above the page with a progress ring, pause, resume and remove, and open their step when tapped. On iOS they're AlarmKit timers: on the Lock Screen, in the Dynamic Island, with an alert also in Silent Mode, and a Live Activity. On the Mac, or without the permission, a notification.
- **Finish page** to consume the ingredients, with the usual confirmation.
- **Hands-free voice control:** turn on the microphone in the cooking mode and say short commands in English or German: "Next", "Back", "Step 3", "Repeat", "Ingredients", "How much flour?", "Timer for 5 minutes", "Stop the timer", "Stop listening". The app answers with speech, and you can interrupt it while it reads. Speech recognition runs on the device where the language supports it. The setting is remembered.
- **Siri** works with the open cooking mode: "Next step in Grocy Mobile", previous step, read the step, how much of an ingredient, start the timer.

## Recipe import

Import recipes from websites (schema.org Recipe data) as Grocy recipes. See [`Guides/Recipe Import/RecipeImportGuide.md`](../Guides/Recipe%20Import/RecipeImportGuide.md).

- Suggested products and units for each ingredient line, with a confirmation per ingredient. New products and units can be created from the import; a new unit is created before its product.
- **Units:** spellings from the system's unit names in many languages; a written unit the household lacks or the product can't use is converted to a household unit of the same kind ("1,5 TL" as 0.5 tablespoons); the unit the product can use is preferred; all unconvertible units of a recipe can be connected at once, with estimated factors. The detected unit shows before a product is chosen.
- **Parsing:** sizes, spoon modifiers ("1 EL, gehäuft"), pack sizes ("3 x 400 g cans"), preparations after the name ("deseeded and thinly sliced"), approximations ("about") as notes, a second amount ("300 g/10½ oz", "1 Dose (400 g)"), servings in dozens, more units (bottle, drop, quart, centimeter, pinch).
- **Matching:** base forms and word classes with the NaturalLanguage framework, ignoring descriptive words ("chopped", "extra virgin"), synonyms (carrot/Möhre, scallion/spring onion), parts of a product (garlic clove, salmon fillet), compound words, the main word ("bread flour" finds Flour). Water, cling film and the like start out not included. Choices are remembered for the next import.
- **Translation:** ingredient names in another language than the household's products are translated on the device (Translation framework) and matched again. Missing languages can be downloaded.
- Ingredient groups from the page's headings; recipe names without the author a site appends.
- Opens in a sheet that zooms out of its button on iOS, and in a sheet on the Mac.

## Apple Intelligence

All on the device, with the FoundationModels framework, where Apple Intelligence is available and turned on in the app settings.

- Suggests the location, product group and quantity unit of a new product, using similar products in the household as examples.
- Suggests products for imported ingredients.
- **Writes a recipe's preparation steps** from its name and ingredients.
- **Rewrites the preparation as you ask** ("make it vegetarian"), keeping its sections. The steps stream in, can be stopped, and can be undone until the recipe is saved.

## Meal plan

Grocy's meal plan, new in the app on iPhone, iPad and Mac.

- Week grid on wide windows (a column per day, a row per section), lists on narrow ones, and a day view. Switch with the menu (⌘1, ⌘2 on the Mac).
- Period bar with previous and next, Today (⌘T), and swiping between days or weeks on iOS.
- Plan recipes, products and notes. Mark as done, consume a recipe, copy a day, put missing products on the shopping list.
- Stock, costs and calories per entry and per day.
- Sections are edited from the meal plan's menu. The first day of the week comes from the server, with an override in the meal plan settings.
- "Add to meal plan" in the recipes' context menu.

## Chores and tasks

- Tracked times are shown and sent in Grocy's format (local time). Before, Grocy ignored the times the app sent and used the current time. Chores tracked by date only never show a time.
- The chores journal marks late executions like Grocy (not skipped, tracked after the scheduled time) and shows the time of tracking when it differs.
- Chores with a period type the app doesn't know no longer crash it.
- Rows spell out the due status next to the row color.
- Create the first chore from the empty overview.
- On the Mac, the skip button sits apart from tracking.
- Tasks settings: due soon days. The due date row of the task form is fixed.
- Two-way Reminders sync for tasks and chores, see below.
- "Never overdue" works west of UTC.

## Batteries

New in the app (3.4.0 only had the master data list):

- Overview with due filters (overdue, due today, due soon), sorting, search and charge times.
- Track a charge cycle from a swipe or the context menu, with a clear button in the form.
- Battery details, batteries journal with filters and undo.
- Master data form, batteries settings (due soon days).
- Create the first battery from the empty overview.

## Equipment

New in the app:

- List and details with the instruction manual (PDF, shown with PDFKit) and notes.
- Edit the notes and pick, replace or remove the manual.
- On the Mac, a table with editing from the context menu, and the details show the manuals.

## Master data, products and userfields

- **Userfields** are edited in every form whose entity has them (products, locations, stores, product groups, quantity units, tasks, task categories, chores, batteries, equipment, recipes), in Grocy's formats. Only edited fields are sent. File and picture fields have one row with show, pick, take and remove; files upload on save.
- **User entities** list their records, which can be created and edited with their userfields.
- **Products can be merged**, like in Grocy's web app: stock, barcodes, conversions, recipe ingredients, meal plan and shopping list entries move to the kept product.
- **Copy a product** from the product list.
- Product descriptions in the list are shown without HTML tags (#139).
- When the stock unit changes, the other units follow like in Grocy's web form (#199).
- The quantity unit conversion form shows the edit title and Save for an existing conversion.
- Master data lists show the counts of userfields and user entities.
- All master data screens got accessibility and design fixes (HIG review), and locations reuse Grocy's web strings and translations.
- Empty fields are sent as Grocy expects them (none instead of -1, defaults for not-null fields).
- The server picks the ID of a new object. Before, the app chose one, which could collide.
- The server's feature flags are respected (location, due date and opened tracking, freezing, multiple shopping lists, chore assignments, price tracking). Hidden features send no values, so Grocy uses the product's defaults.

## Users and permissions

- User management for everyone, like in Grocy's web app (it was behind developer mode): list with avatars, create, edit and delete users with picture and userfields.
- Admins can edit permissions (Grocy only lets admins read them). Without login on the server, the form has no password fields.
- Edit your own name, password and picture in the settings.
- The current user is determined with `/api/user` (#255).
- The username isn't capitalized or autocorrected.

## Settings

- Structured like the system settings: your account on top (picture, name and server; user details, server information, reset cache, logout with confirmation), then General, then one page per area named like the area, then App log (with a progress bar while it loads, shared once it's complete) and About.
- Only areas the server turns on get a page. Price decimal places only show with price tracking.
- New Grocy user settings: tasks due soon days, round up shopping list amounts, recipe ingredient grouping and checkboxes, show all out of stock products, meal plan first day of the week, calendar colors.
- The server's configuration and every Grocy user setting are read completely.
- Server settings don't write back the loaded value, and a failed change is undone.
- On the Mac, the settings window has a pane per page in its toolbar, like Mail or Safari.

## Reminders sync

3.4.0 exported the shopping list to Reminders one way and recreated every reminder on each run. Now:

- **Shopping lists** sync both ways with their own list in Reminders ("<name> (Grocy Mobile)"). Grocy decides names, amounts and notes; checking off or reopening in Reminders changes the item in Grocy; reminders added there become free-text items. Reminders are updated in place.
- **Tasks** sync with their own list: due day and description; checking off completes the task; new reminders become tasks.
- **Chores** sync with their own list: next due date; checking one off tracks it, and the reminder comes back with the next due date.
- Automatic syncs after a reload, when Reminders change, when the app comes to the foreground, every five minutes while it's open, and in the background on iOS. Each area's settings show the last sync, Sync Now and unlinking. Logging out unlinks all lists.

## Siri and Shortcuts

- **Stock Amount:** "How much milk do I have in Grocy Mobile?" says the amount with its unit and how much is opened, and returns it to a shortcut.
- **Open Product** and **Consume Product** use the quick open or consume amount unless an amount is given, then say what's left. Consume can mark it as spoiled and applies the "below min. stock to shopping list" setting.
- **Add to Shopping List** uses the default list unless one is chosen.
- **Cooking:** next step, previous step, read the step, ingredient amount, start a timer.
- Siri phrases also work in German.
- The intents run in the background and wait for the automatic login.

## Widgets

- New **shopping list**, **chores** and **tasks** widgets, also on the Lock Screen.
- The stock widget works better with VoiceOver, larger text and tinted Home Screens.
- The header count is spoken with its meaning in VoiceOver.
- The shopping list widget only fetches the listed products.
- A **Live Activity** for cooking timers.
- Links from widgets open their place from the top.

## Apple Watch

New companion app for watchOS 26:

- Shopping list, tasks and chores, with the counts on the home screen (chores due today or overdue).
- Check off items and tasks, and track chores, on the watch. The iPhone carries them out with its login; until then they show as pending. Chores are tracked with the watch's time.
- The watch gets its data from the iPhone, keeps the last state and works without the iPhone nearby. It never connects to the Grocy server.

## Mac

- **Tables like Grocy's web app** are the default for the stock overview, shopping list, chores, tasks, batteries, equipment, recipes, all master data lists, userfields, user entities and records, and the stock, stock summary, chores and batteries journals. A layout picker switches back to the list.
  - Columns can be sorted, resized, reordered and hidden. The stock table and the journals share their visible columns and sort with Grocy's web app (saved 10 seconds after the last change).
  - Grocy's web columns, including userfields; status in a tinted capsule; products with a picture are marked.
  - Context menus with the list's actions; a double click opens stock entries; journals can undo selected entries.
- **Reload** button with ⌘R in the overviews and journals with tables (tables can't be pulled to refresh), with turning arrows while it reloads.
- **Windows:** the journals, the cooking mode (one per recipe), the app log and About open in windows of their own. Side windows aren't restored, so the main window opens at launch.
- **Sheets:** new items, the account's details, form sub-pages (units, recipe ingredients, recipe import) and stock, chore and battery actions open in sheets. Sheets that show a list have a minimum size.
- The product form shows every part on one page, its sub-pages open from the products table, and the picture can be chosen from a file.
- Open and Consume are separate in the consume form; forms with a back button have no Cancel button; the stock forms' Clear button sits apart from the actions.
- Opening a recipe no longer crashes the app. Sorting the stock table no longer crashes the picture cells.
- File > Print (⌘P) prints the open recipe or opens the shopping list's print options.
- Help tags on icon-only buttons; the stock overview's filter button opens the filter; the stock overview is marked in the sidebar and shows full rows at launch.

## Server connection, login and Home Assistant

- **Self-signed certificates:** when the system refuses a certificate, the login shows the host, subject and SHA-256 fingerprint and lets you trust it. The trust is saved per server profile and can be removed in the profile form (#195). Home Assistant Ingress uses it too.
- **Connection status:** when the server can't be reached, a small status above the tab bar or at the bottom of the sidebar says so, with the time of the last update. The app keeps showing the saved data, tries again every 30 seconds and when the network comes back, then reloads what changed and what failed. 502 to 504 from a proxy count as not reachable. A server that's down at launch is retried too. Tapping the status checks the server.
- The server's error message is shown when a write fails.
- Cancelled requests aren't shown as errors.
- **Home Assistant Ingress:** one token request at a time on the socket, a safe WebSocket URL, the session sent with file requests too, and no leaked sessions on reconnect.
- Custom headers with the same or no name no longer crash the app.
- Clearer permission prompts for the local network, camera, microphone, speech recognition, Reminders and alarms, also in German.
- Deleting a server profile asks first; on the Mac it can be deleted from the context menu.

## Onboarding, What's New and About

- New welcome and login screens with feature rows, clearer server selection and server profile form.
- A **What's New** screen after each update with new highlights, also available from About.
- About is grouped into "Grocy Mobile" (version, developer, GitHub, translators, libraries) and "Grocy" (thanks to Bernd Bestel, link). The translators list includes all translators from Grocy's localization files.

## Design and consistency

- Filter capsules float in a bar above the lists on all platforms, with the glass button style, a badge with the number of filters, and one filter sheet per overview and journal, whose Clear filter button only shows while a filter is set. The title above them no longer flickers.
- Toolbars are consistent: list options at the leading edge, actions at the trailing edge, journals in their own group, and a journal's Close button first at the leading edge, apart from its filter and sort; add buttons zoom their sheet out of the plus button on iOS.
- Forms behave and look the same everywhere, built from shared components.
- Consistent symbols across the app, the widgets and the watch.
- Row icons in content rows use the text color.
- One picture cache and loader for products, users and recipes.

## Accessibility

- Status colors stay on the symbols, with readable text (yellow text was about 2:1 contrast).
- Filter capsules, pickers, color pickers, formatting buttons and the mise en place checklist tell VoiceOver their name and state.
- Stock entries, chores and the journal say their status in text, not only by color. Pictures, logos and markers have labels. Icon-only buttons and swipe actions have names.
- The calendar grows with the text size; chore and battery details move below their labels at the largest sizes; stock rows size by their content.
- No moving animations with Reduce Motion (meal plan, calendar, formatting bar, server status, pickers, timers).
- Minimum hit targets throughout.

## Error handling

- When an action fails (consume, open, track, undo, delete, copy, pictures, server settings, userfield files, price history, users, inverse conversions), the app says so and why, instead of only logging it. Loading problems stay unobtrusive.
- Recipes, the shopping list and stock entries tell a failed load, an empty list, a filter that hides everything and an empty search apart.
- "Try again" shows progress; the server problem view opens the app log.
- Encoding errors are reported instead of crashing.

## Performance

- Faster lists, especially with many products: lookups are built once per update instead of per row; stock rows look up their objects by ID.
- Formatters are cached; Grocy dates are parsed without creating formatters each time.
- Pictures are decoded at the size they're shown and cached.
- The due badge is counted without sorting, in its own view, so syncs don't redraw the whole tab view.
- Display-only stock elements are kept out of the database.

## Localization

- German is complete for all new features, including permission prompts and Siri phrases.
- Complete Spanish translation (#260).
- Stale strings were removed and Grocy's matching translations imported, also for locations.

## Privacy

- Privacy manifests for the app, the widget and the Watch app. No tracking, no data collected.
- Speech recognition runs on the device where possible. Apple Intelligence and translation run on the device.

## Bug fixes

- Launch crash after updating, caused by the stored purchase price type (#291).
- Crash after a stock sync or a purchase (deleted stock elements still shown).
- Crash after first install, updates and server changes (cache problems).
- Crash reading 12-hour timestamps (#250).
- Crash with chores of an unknown period type.
- Crash with custom headers with the same or no name.
- Crash when opening a recipe on the Mac, and when sorting the Mac stock table.
- Voice control crash when it starts.
- Freeze or update loop when opening a stock entry or a product's stock entries from the calendar.
- Stock entries of other products were removed when one product's entries loaded.
- "Never overdue" was always off when editing a stock entry, and wrong west of UTC.
- Siri's consume didn't add products below min. stock to the shopping list.
- Chore and task tracking used the current time instead of the tracked time.
- Unit conversions (#212, #186, #121, #40, #192), barcode amounts (#257), shopping list units (#114), auto reload (#112), HTML in descriptions (#139), unit form (#199), close-focus cameras (#204), full swipe consume (#225), "Disable own stock" (#230), filter message (#253).
- The due date row in the task form.
- New objects could get an ID that already existed.

## For developers and agents

See [`AGENTS.md`](../AGENTS.md) for the architecture and conventions.

- **Targets:** new watchOS target `Grocy Watch Watch App` (bundle ID `georgappdev.Grocy.watchkitapp`, embedded in the iOS build only) with a shared scheme. The app, widget and watch share version 4.0.0, build 57.
- **Deployment targets:** iOS, macOS, visionOS and watchOS 26.6 (the newest minor version of the 26 releases). `GrocyAPP.supportedVersions` is `["4.7.1", "4.8.0", "4.8.1"]`; features Grocy 4.8.0 introduced are checked with `GrocyAPP.ServerFeature` and `GrocyViewModel.serverSupports(_:)`.
- **New frameworks:** AppIntents, AlarmKit, ActivityKit, Speech, AVFAudio, NaturalLanguage, Translation, FoundationModels, PDFKit, EventKit (two-way), WatchConnectivity, Charts.
- **Dependencies:** `swift-rich-html-editor` 3.3.1. The CodeScanner package is no longer used.
- **New String Catalogs:** `InfoPlist.xcstrings` (permission prompts) and `AppShortcuts.xcstrings` (Siri phrases).
- **Model:** new `SystemConfig` and `GrocyUserSettings` cover every key; `StockElement.storedProduct` (original name `product`) with a computed `product`; `ConnectionProblem`; `CookingSession`; `RecipeImportSession`; `ReminderSync`/`ReminderStore`; `QuantityUnitConversionResolver`; tested filter models for stock, shopping list and global search; one consume path (`grocyVM.consumeProduct`); login and user saving in the view model; `postMDObject` lets the server assign IDs (`createdObjectID`).
- **Code style:** the whole codebase is formatted with swift-format (160 columns); CI fails on unformatted files.
- **CI:** GitHub Actions run the unit tests on an iPhone simulator and the swift-format check on every pull request.
- **Tests:** Swift Testing for new code; integration tests and UI tests against a Grocy 4.8.1 or 4.7.1 test server in Docker (`TestServer/`, `GROCY_VERSION`), with HTTPS and a self-signed certificate, and a seed script for a large household.
- **Docs:** `AGENTS.md`, the recipe import guide, and changelogs for 3.0.1 to 4.0.0.
- Dead code and unused API endpoints were removed (for example the `StockProduct` model).

## Contributors

Thanks to Santiago Rodriguez (santirguez) for the complete Spanish translation (#260), FideliusFalcon for the current user detection in user management (#255), and all translators of Grocy and Grocy Mobile.
