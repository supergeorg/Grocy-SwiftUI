# Grocy Mobile

[<img src="Assets/AppStore_Badge.svg">](https://apps.apple.com/us/app/grocy-mobile/id1567803209)
[<img src="Assets/Mac_AppStore_Badge.svg">](https://apps.apple.com/us/app/grocy-mobile/id1567803209)

<img src="Screenshots/README/header.jpg" alt="Grocy Mobile, the native client for Grocy">

A native client for [Grocy](https://grocy.info/) on iPhone, iPad, Mac and Apple Watch, available on the App Store and the Mac App Store. Deutsch: [siehe unten](#deutsch).

## Screenshots

<table>
  <tr>
    <td><img src="Screenshots/README/iphone-stock-overview.jpg" width="200" alt="Stock overview"></td>
    <td><img src="Screenshots/README/iphone-recipes.jpg" width="200" alt="Recipes"></td>
    <td><img src="Screenshots/README/iphone-recipe.jpg" width="200" alt="Recipe"></td>
    <td><img src="Screenshots/README/iphone-cooking-mode.jpg" width="200" alt="Cooking mode"></td>
  </tr>
  <tr>
    <td align="center">Stock overview</td>
    <td align="center">Recipes</td>
    <td align="center">Recipe</td>
    <td align="center">Cooking mode</td>
  </tr>
  <tr>
    <td><img src="Screenshots/README/iphone-calendar-next-up.jpg" width="200" alt="Calendar: next up"></td>
    <td><img src="Screenshots/README/iphone-calendar-month.jpg" width="200" alt="Calendar: month"></td>
    <td><img src="Screenshots/README/iphone-purchase.jpg" width="200" alt="Purchase"></td>
    <td><img src="Screenshots/README/iphone-quick-scan.jpg" width="200" alt="Quick Scan"></td>
  </tr>
  <tr>
    <td align="center">Calendar: next up</td>
    <td align="center">Calendar: month</td>
    <td align="center">Purchase</td>
    <td align="center">Quick Scan</td>
  </tr>
</table>

<img src="Screenshots/README/ipad-stock-overview.jpg" width="820" alt="Stock overview on iPad">

<img src="Screenshots/README/watch-overview.png" width="200" alt="Apple Watch: overview"> <img src="Screenshots/README/watch-shopping.png" width="200" alt="Apple Watch: shopping list">

## English

Grocy Mobile is a companion for [Grocy](https://grocy.info/), the self-hosted groceries and household management app. It doesn't work on its own: you need access to a Grocy server. Version 4.0 of the app requires **Grocy 4.8.1**; 4.8.0 and 4.7.1 are still supported. To try it out, connect to one of the public demo servers from the login screen.

### Features

- **Stock:** overview with quick filters (due soon, overdue, expired, below min. stock), purchase, consume, open, transfer, inventory, stock entries and the journal
- **Quick Scan** (iPhone and iPad): scan barcodes to purchase, consume or open products, with an external barcode lookup for unknown products
- **Shopping lists**, synced with Reminders if you like, and printable
- **Recipes** with the stock status of every ingredient, import from websites, printing and a **cooking mode** with one step per page, timers started from the text (with Live Activities) and hands-free voice control
- **Meal plan** by day or week, and putting what's missing on the shopping list
- **Calendar** of everything that's due: products, chores, tasks, batteries and the meal plan, as "Next up" or by month, week and day
- **Chores, tasks, batteries and equipment**
- **Master data** and **user management** with permissions
- **Widgets**, an **Apple Watch app** (shopping list, tasks and chores) and **Siri and Shortcuts**
- **Apple Intelligence** suggests a new product's location, product group and unit, matches imported ingredients to your products and rewrites preparation steps
- Login with your own server, a **Home Assistant Ingress** ([guide](Guides/Home%20Assistant%20Ingress/HomeAssistantIngressGuide.md)) or self-signed certificates; server profiles sync with iCloud
- Choice of app icons, and translations into about 30 languages

### Requirements

- iOS / iPadOS 26.6, macOS 26.6 (Tahoe) or later; the app is built for the Liquid Glass design and doesn't support older versions
- A Grocy 4.8.1, 4.8.0 or 4.7.1 server, or one of the demo servers

### Development

Open `Grocy Mobile.xcodeproj` in the newest Xcode and run the `Grocy Mobile` scheme. The architecture, the code conventions, formatting with `swift-format` and the tests (including integration tests against a Grocy server in Docker, see [TestServer](TestServer/README.md)) are described in [AGENTS.md](AGENTS.md). Release notes are in [Changelogs](Changelogs/).

Do you want to help translate the app? Head to the [Translation Guide](Guides/Translation/TRANSLATION.md).

## Deutsch

Grocy Mobile ist eine Begleiter-App für [Grocy](https://grocy.info/), die selbst gehostete Verwaltung für Lebensmittel und Haushalt. Sie ist nicht alleine lauffähig, du brauchst Zugriff auf einen Grocy-Server. Version 4.0 der App setzt **Grocy 4.8.1** voraus; 4.8.0 und 4.7.1 werden weiterhin unterstützt. Zum Ausprobieren kannst du dich bei der Anmeldung mit einem der öffentlichen Demo-Server verbinden.

### Funktionen

- **Bestand:** Übersicht mit Schnellfiltern (bald fällig, überfällig, abgelaufen, unter Mindestbestand), einkaufen, verbrauchen, öffnen, umlagern, Inventur, Bestandseinträge und Journal
- **Quick Scan** (iPhone und iPad): Barcodes scannen, um Produkte einzukaufen, zu verbrauchen oder zu öffnen, mit externer Barcode-Suche für unbekannte Produkte
- **Einkaufszettel**, auf Wunsch mit Erinnerungen abgeglichen, und druckbar
- **Rezepte** mit dem Bestandsstatus jeder Zutat, Import von Webseiten, Drucken und einem **Kochmodus** mit einem Schritt pro Seite, Timern direkt aus dem Text (mit Live Activities) und Sprachsteuerung ohne Hände
- **Speiseplan** nach Tag oder Woche, Fehlendes auf den Einkaufszettel setzen
- **Kalender** für alles Fällige: Produkte, Hausarbeiten, Aufgaben, Batterien und der Speiseplan, als „Als Nächstes“ oder nach Monat, Woche und Tag
- **Hausarbeiten, Aufgaben, Batterien und Ausstattung**
- **Stammdaten** und **Benutzerverwaltung** mit Berechtigungen
- **Widgets**, eine **Apple-Watch-App** (Einkaufszettel, Aufgaben und Hausarbeiten) sowie **Siri und Kurzbefehle**
- **Apple Intelligence** schlägt Ort, Produktgruppe und Einheit eines neuen Produkts vor, ordnet importierte Zutaten deinen Produkten zu und überarbeitet Zubereitungsschritte
- Anmeldung am eigenen Server, über **Home Assistant Ingress** oder mit selbst signierten Zertifikaten; Serverprofile werden über iCloud abgeglichen
- Auswahl an App-Icons und Übersetzungen in rund 30 Sprachen

### Voraussetzungen

- iOS / iPadOS 26.6, macOS 26.6 (Tahoe) oder neuer; die App ist für das Liquid-Glass-Design gebaut und unterstützt keine älteren Versionen
- Ein Server mit Grocy 4.8.1, 4.8.0 oder 4.7.1 oder einer der Demo-Server

### Entwicklung

Öffne `Grocy Mobile.xcodeproj` im neuesten Xcode und starte das Schema `Grocy Mobile`. Architektur, Konventionen, Formatierung und Tests sind in [AGENTS.md](AGENTS.md) beschrieben (auf Englisch).

Du möchtest helfen, die App zu übersetzen? Dann schau dir den [Übersetzungs-Guide](Guides/Translation/TRANSLATION.md) an.
