# Recipe Import

Grocy Mobile can import a recipe from a website as a Grocy recipe. The ingredients get linked to products, and the preparation is saved as numbered steps. The feature is still a work in progress.

The person opens it from the recipes list ("Import recipe from website"). They enter a URL, review and correct the result, and save it.

## Overview

```
Website URL
   │  RecipeParser.fetch(from:)          URLSession, regex for <script type="application/ld+json">
   ▼
JSONParsedRecipe                          schema.org/Recipe, every field but `name` optional
   │  RecipeImportMapper.draft(from:)     IngredientLineParser + product / unit matching
   ▼
RecipeImportDraft                         edited in RecipeImportView / RecipeImportIngredientFormView
   │  RecipeImportView.saveRecipe()
   ▼
Grocy: picture upload → recipes → recipes_pos (one per ingredient)
```

There's no HTML scraping and no third-party parser. Only websites that embed **schema.org/Recipe JSON-LD** are supported. Most large recipe sites do, for example Chefkoch, BBC Good Food and AllRecipes. Sites that inject JSON-LD with JavaScript aren't supported, because the page is not rendered.

## Files

| File | Role |
|------|------|
| `Views/Recipes/Import/RecipeParse.swift` | `RecipeParser`: extracts the JSON-LD blocks, finds `Recipe` nodes (also inside `@graph`), and builds `JSONParsedRecipe` with its supporting types (`Ingredient`, `InstructionStep`, `IsoDuration`, `NutritionInfo`, `DietType`, …). Malformed fields are skipped with a warning instead of failing. The recipe's `image` may be a reference to a node of the `@graph` (`{"@id": "…#primaryimage"}`, e.g. Chefkoch), which is resolved; without any picture, the page's `og:image` is used. `diagnose(html:)` explains why a page yields no recipe. The name loses an author the site adds (`cleanedName`: "Rahmfladen von pzychobunny", using the resolved `author` or the page's `<h1>`). schema.org has no ingredient groups, so `ingredientGroups(in:for:)` finds the ingredients in order in the page's text and takes the headings between them (`<h2>`–`<h6>` or an element with a `group-name`/`group-title` class) as groups ("Für den Vorteig"); they become the ingredients' `ingredientGroup` and are shown above the first ingredient of each group. |
| `Model/Recipes/Import/IngredientLineParser.swift` | Splits a line like `"2-3 EL Olivenöl, kaltgepresst"` into amount, amount text (for ranges), unit, name and note (`ParsedIngredientLine`). Sizes ("1 kl. Glas", "2 large eggs"), how full a spoon is ("1 EL, gehäuft Zucker"), a container after a weight ("400g can chopped tomatoes") and a preparation after the name without a comma ("1 onion finely sliced", "oil for frying", as on BBC Good Food) become notes, so the name matches the product and "and" in a preparation doesn't split the line. Approximations before the amount ("etwa", "ca.", "about") and modifiers before the unit ("4 gestr. TL") become notes too. A second amount after a slash ("300g/10½oz") or in parentheses ("1 Dose (400 g)", "2 tbsp butter (about 30g)") is kept as `alternativeQuantity`. `KnownIngredientUnit` lists common units with their UN/CEFACT codes; their spellings come from `IngredientUnitSpellings`. |
| `Model/Recipes/Import/IngredientUnitSpellings.swift` / `IngredientUnits.xcstrings` | How units are written in each language. Units that measure (g, ml, spoons, cups, oz) come from the system's localized unit names (`MeasurementFormatter`, CLDR), so they're known in every language. Counting units (pinch, clove, bunch, can) and abbreviations the system doesn't know ("EL", "c. à s.") come from the String Catalog `IngredientUnits`, whose values are `Name|Plural|other spellings`; its key `of` lists the words between unit and ingredient ("of", "de", "d'", "di"). Units are looked up in the recipe's language and English (`recipeLanguage`, set by `IngredientLineParser.parse(_:language:)`), or in every language when it's unknown. |
| `Model/Recipes/Import/IngredientWordAnalysis.swift` | Splits names into words with NaturalLanguage: base forms (lemmas, "oignons" → "oignon") and word classes, so descriptive words (adjectives, participles: "hachées", "émincés") and function words ("d'", "de la") are left out in every language NaturalLanguage can tag (English, German, French, Spanish, Portuguese, …; not Italian or Dutch). Other languages fall back to `stem(_:)` and the word lists. `usesNaturalLanguage` switches it off for comparisons. |
| `Model/Recipes/Import/RecipeImportTranslation.swift` | Translates the ingredient names on the device (Translation framework) when the recipe's language differs from the household's (`householdLanguage`, recognized from the product names), and matches them again (`applyTranslations(_:to:)`). With installed languages it runs right after loading; otherwise the review offers *Translate ingredients*, which downloads the languages through `translationTask`. A translation is used when its product scores higher, and shown on the ingredient (`translatedName`) either way. The iOS simulator can't translate (status `.unsupported`); test it on a Mac or a device. |
| `Model/Recipes/Import/RecipeImportDraft.swift` | `RecipeImportDraft` and `ImportedIngredient` (the editable state), plus `RecipeImportMapper`, which builds the draft and applies Grocy's unit rules. |
| `Model/Recipes/Import/IngredientMatcher.swift` | The matching of products (`productCandidates(for:note:)`, scored) and quantity units (`quantityUnitMatch(for:knownUnit:)`), the match quality (`IngredientMatchQuality`), and the names suggested for new quantity units. |
| `Model/Recipes/Import/IngredientVocabulary.swift` | The word lists of the matching, in German and English: descriptive words, synonym groups, parts of a product ("zehe", "filet") and things that aren't products ("Wasser", "cling film"). |
| `Model/Recipes/Import/RecipeImportProductAliases.swift` | The products the person chose for ingredients, stored on the device by normalized names (at most 500), so the next import matches them exactly. |
| `Model/Recipes/Import/RecipePreparationFormat.swift` | The HTML format for the recipe's preparation (see below), in both directions: steps → HTML and HTML → steps. |
| `Model/Recipes/RecipeAmountConversion.swift` | Converts between an ingredient's display unit and the product's stock unit. The recipe ingredient form uses it too. |
| `Views/Recipes/Import/RecipeImportView.swift` | URL field, loading, review form, and saving. |
| `Views/Recipes/Import/RecipeImportIngredientFormView.swift` / `…RowView.swift` / `RecipeImportUnitConversionFormView.swift` | Editing one imported ingredient: include it or not, product (pick one of the similar products, or create one with `MDProductFormView`), amount, unit (create one with `MDQuantityUnitFormView`, or connect it to the product with `RecipeImportUnitConversionFormView`), note, group, variable amount. The row names suggested matches and missing units in text. |
| `Views/Recipes/Import/RecipeImportConnectUnitsView.swift` | *Connect units*: adds the conversions for all units of the recipe that can't be converted yet, in one go. |
| `Grocy MobileTests/Model/RecipeImportTests.swift` | Swift Testing suites for the line parser, the recipe picture, the preparation format, the mapping and the amount conversion. |
| `Grocy MobileTests/Model/RecipeImportLanguageTests.swift` | Units, matching and translations in other languages (French, Spanish, Italian, Dutch, Polish). |
| `Grocy MobileTests/Model/RecipeImportMatchingTests.swift` | Cases found by importing real recipes: second amounts, approximations, descriptive words, synonyms, parts, non-products, remembered choices, connecting units. |

## Mapping to Grocy

**Products.** `productCandidates(for:note:)` scores every active product against the ingredient's name and note. Words are compared normalized (case, diacritics, `ß`/`ss`) and stemmed (`stem(_:)` removes English and German plural and adjective endings, so "getrockneter" and "getrocknet" are the same).
Synonyms (`IngredientVocabulary.synonymGroups`) become the first name of their group on both sides, so "Möhren" are "Karotten" and "scallions" are "Spring onions". Descriptive words (`descriptivePhrases`: "gehackt", "frisch", "large", "extra virgin") are left out of the comparison: "gehackte Mandeln" are "Mandeln". A product described the same way gets 5 more ("Gehackte Tomaten" for "gehackte Tomaten"), and a product described in a way the ingredient isn't gets at most 70 (5 less for each such word), so it's only suggested ("Gehackte Tomaten" for "Tomaten").

| Score | Rule | Example |
|-------|------|---------|
| 110+ | The name, made more specific by words of the note | "Thymian (getrockneter)" → "Thymian, getrocknet" |
| 100 | The same name | "Champignons" → "Champignon", "Eier" → "Ei" |
| 200 | The person chose the product for the same ingredient before (`productAliases`) | "Spitzpaprika" → "Gelbe Paprika" |
| 100 | A compound of the product and a portion (`unitParts`) | "Knoblauchzehe" → "Knoblauch", "Lorbeer" → "Lorbeerblätter" |
| 70–95 | All words of the product appear in the ingredient; 5 more when it has the ingredient's last (main) word | "saure Sahne" → "Sahne", "bread flour" → "Flour", not "Bread" |
| 85 | A compound of the product and something made from it (`likelyParts`) | "Lachsfilet" → "Lachs", "Zitronensaft" → "Zitronen" |
| 55 | The product, or its stem, is the end of a compound word | "Schweineschnitzel" → "Schnitzel", "Gemüsezwiebel" → "Zwiebeln" |
| 50 | The product is made from the ingredient | "Zitrone" → "Zitronensaft" |
| 40–55 | The product is more specific than the ingredient (also any oil for "Öl") | "Thymian" → "Thymian frisch", "Mehl" → "Weizenmehl" |
| 40 | A typo (1 letter from 5 letters on, 2 from 8 on) | "Jogurt" → "Joghurt" |

The best candidate is selected. From 100 on it's an exact match; below, it's *suggested*: the row says "Suggested", and the form shows the reason and the other candidates (*Similar products*). Selecting a product, also the suggested one, makes it the person's choice; after saving, these choices are remembered (`RecipeImportProductAliases`). Grocy requires a product for every ingredient. Ingredients without one are shown, but not saved, and the form footer counts them. Things that aren't kept in stock (`isNonProduct`: "Wasser", "Fett für die Form", "plastic wrap") start out not included, unless a product has exactly their name.

**Units the household lacks.** When the written unit has no quantity unit, or the product can't use it, `convertedUnit(for:product:)` converts the amount with `Measurement` to another of the household's units of the same kind (volume or mass), the one closest in size that the product can convert to its stock unit: "1,5 TL" becomes 0.5 "Esslöffel", and the written amount stays as the text Grocy shows. It works with the units' names in any language, as they're found through `IngredientUnitSpellings`. Rows show the unit before a product is chosen.

**Quantity units.** `quantityUnitMatch(for:knownUnit:)` matches, as exact: a unit's name or plural name; any spelling of the same `KnownIngredientUnit` ("g" finds "Gramm" or "Grams", "EL" finds "Esslöffel" or "Tablespoon"); a word of the unit's name ("g" finds "Gramm (g)"). As suggested: the same stem ("Dosen" finds "Dose") or, for unknown units, an abbreviation of the name. When several units fit ("Pck." fits Grocy's default "Pack" and the household's "Packung"), the one the product can use comes first: its own units and those that convert to its stock unit, then the units other products use (`preferredUnits(for:)`). The same goes for the unit for pieces.

When no unit matches (`hasUnmatchedUnit`), the row says so and the form offers *Create quantity unit*. Its name is the full name of a known unit in the recipe's language (`IngredientUnitLanguage.detect(in:)`, from units like "EL" or "tbsp"; the app language for "g" or "ml"), e.g. "TL" → "Teelöffel", or the unit as written. When the product is missing too, the unit comes first: the form shows *Create quantity unit* above the similar products, and *Create product* then starts with the new unit as its stock, purchase, consume and price unit (`MDProductFormView(quantityUnitID:)`), so Apple Intelligence doesn't suggest one. After a product or unit was created, `fillMissingMatches(in:)` fills in the other ingredients that were missing it, so one new "Bund" serves parsley and chives. Choices of the person stay as they are.

Ingredients whose names match no product (`needsIntelligenceMatch`) are offered to Apple Intelligence after loading, when it's available and turned on (`useAppleIntelligence`). `RecipeImportView.matchWithAppleIntelligence()` asks `AICategoryMatcher` one ingredient at a time (the model answers one request at a time; each match uses a fresh session, so the context doesn't fill up). The model gets the products (at most 120, those sharing the most letter triples with the ingredient: `intelligenceCandidates(for:)`) plus a "None of these products" option, so it can decline. Only very confident matches are used: answers below a confidence of 0.9 are left out, and the rest are checked with a second question in a fresh session (`AICategoryMatcher.confirmMatch(word:categoryName:)`, "Does the word name the same thing as the category?"). The second question has no list to choose from, so the model can't settle for the closest product ("Paprikaschote" → "Butterschmalz"). A match is set with `intelligenceSuggested(_:for:)` as `IngredientMatchQuality.intelligence`, labeled "Apple Intelligence" in the row and form, and counts as a suggestion to check. `RecipeImportIntelligenceProgressView` shows the progress with a Stop button; loading another recipe, saving or closing also stops it.

While the person looks at an ingredient without a product, `RecipeImportIngredientFormView` already asks Apple Intelligence for the location, product group and quantity unit of the product to create (`ProductPropertySuggester`, with the recipe line as a hint for the unit). *Create product* passes the suggester to `MDProductFormView`, which fills in the suggestions as they arrive and shows the progress while they don't.

When the unit exists but can't be converted to the product's stock unit (`needsUnitConnection(_:product:)`, e.g. "Bund" for parsley stocked in pieces), only "any amount in stock" can be checked. The form then offers *Connect “Bund” to “Petersilie”*, which adds a product-specific conversion (`productID` set, from the unit to the stock unit) and applies the unit rules again (`unitChanged`), so the amount is checked against the stock. Creating a unit leads straight to this step, as a new unit has no conversions yet. *Connect units* in the import form (`unitConnections(in:)`, `RecipeImportConnectUnitsView`) does this for all such units of the recipe at once, one conversion per product and unit. Its factor is estimated where possible (`suggestedFactor(for:quID:product:)`): from the other amount on the website ("2 EL (30 g)": 15 g), or 15 and 5 for a tablespoon and teaspoon of a product stocked in grams or milliliters. After new conversions are loaded, `refreshConversions(in:)` applies the unit rules again.

**Amounts.** Grocy stores an ingredient's amount in the product's *stock* unit. `qu_id` is only the unit the amount is shown in. So:
- Without a unit ("3 eggs"), the product's consume unit is used. When that unit measures (`KnownIngredientUnit.isMeasure`, e.g. grams), the amount counts pieces ("1 Zwiebel" isn't "1 Gram"), so the quantity unit for pieces is used. Without one, the amount goes into *Variable amount* and only "any amount in stock" is checked.
- A unit word at the end of a compound word becomes the unit (`KnownIngredientUnit.compoundSuffixes`): "1 Paprikaschote" is 1 piece of "Paprika", "2 Knoblauchzehen" are 2 cloves of "Knoblauch".
- When the unit is only suggested, the website's amount and unit go into *Variable amount*, so the recipe shows them as written.
- A vague quantity without a number ("n. B. Salz", kept as `vagueAmount`) becomes the *Variable amount*.
- With a convertible unit, the amount is converted to the stock unit when saving.
- Without a conversion, a missing amount, or an unknown unit ("1 pinch of salt"), *Only check if any amount is in stock* is turned on. The amount is then kept as entered, and the original text goes into *Variable amount*.
- When the written unit can't be converted but the line's other amount can (`alternativeQuantity`, "1 Dose (400 g) Tomaten" for tomatoes in grams), the other amount is used, and the written one becomes the *Variable amount* ("1 Dose").
- Ranges ("2-3") use the upper bound as the amount and keep the text as *Variable amount*.

**Several ingredients in one line.** `IngredientLineParser.split(_:language:)` splits a name at the word for "and" of the recipe's language (`conjunctions(for:)`, for every app language that separates words with spaces) and at "&" and "+". The language is recognized from the ingredient lines with `NLLanguageRecognizer` (`language(of:)`) and kept in the draft. Short lists are often taken for another language, so when it's neither German nor English, the units decide ("EL" or "tbsp"). Without a recognized language, only the unambiguous words of all languages are used ("und", "and", "och", not "e" or "en"). Parts without their own amount get the line's amount and unit: "2 EL Öl und Essig" becomes "2 EL Öl" and "2 EL Essig", "n. B. Salz und Pfeffer" becomes "n. B. Salz" and "n. B. Pfeffer"; the note applies to all of them. Lines are split when loading (`splitAutomatically(_:language:)`), unless a product has the whole name; those can still be split with the *Split* swipe or context menu action (`split(ingredientID:in:)`). "oder"/"or" isn't split, as it names alternatives.

**Servings.** These are read from the first number in `recipeYield` ("4 Portionen", "Serves 2-3"), times 12 for dozens ("2 dozen cookies"). The fallback is 1.

## Preparation format

The preparation is saved in the recipe's `description` as plain HTML. It renders in Grocy's web UI and stays editable in the rich text editor, and it can be split into steps again later, for example for a step-by-step cooking mode:

```html
<p>An optional introduction.</p>
<h3>Section name</h3>
<ol>
  <li><p><strong>Optional step title</strong></p><p>Step text.</p></li>
  <li><p>Next step.</p></li>
</ol>
<p><a href="https://example.com/recipe">Source</a></p>
```

Each `<li>` of an `<ol>` is one step, numbered across sections. An `<h3>` names the section that follows it. If a website puts all its instructions into one text, that text is split at line breaks. `steps(fromHTML:)` falls back to paragraphs for HTML without an `<ol>`, such as recipes written in the web UI.

The introduction is the recipe's schema.org `description`. Many sites fill it with text for search engines ("Über 26 Bewertungen und für beliebt befunden. Mit ► Portionsrechner") that the page itself never shows. `RecipeParser.shownDescription` keeps only the sentences that appear in the page's visible text (without `<head>`, scripts and styles), so this works on any site without knowing its wording. If the page doesn't show the recipe's name either, its text is probably rendered with JavaScript, and the description is kept as it is.

## Saving

`saveRecipe()` works in this order:
1. If *Import picture* is on, it downloads the image, converts it to a JPEG of at most 2000 px (ImageIO, so WebP works too), and uploads it to the `recipepictures` file group. If this fails, the recipe is imported without a picture.
2. It posts the recipe (`findNextID(.recipes)`) and remembers `createdRecipeID`.
3. It posts one `recipes_pos` per ingredient to save (`RecipeImportMapper.recipePos(for:id:recipeID:)`). Each saved ingredient is marked as saved, so if some fail, the person can fix them and save again without creating a duplicate recipe or ingredient.
4. It resyncs `.recipes` and `.recipes_pos`, and remembers the products the person chose.

## Extending

- **New unit spellings or a new language's units:** translate the keys of `IngredientUnits.xcstrings` (`Name|Plural|other spellings`, and the connectors under `of`); measuring units only need abbreviations the system doesn't know. A new unit is a case of `KnownIngredientUnit` (with a `dimension` when it measures) and a key in the catalog. Add a test case in `RecipeImportLanguageTests`.
- **Synonyms, descriptive words, parts, non-products:** add them to `IngredientVocabulary` (descriptive words only where NaturalLanguage doesn't recognize them as adjectives or participles). A name may be in only one synonym group; put German and English names of a product in the same group.
- **Vague quantities** ("nach Belieben", "to taste") are listed in `IngredientLineParser.vagueQuantities`. They become the note.
- **More schema.org fields:** `JSONParsedRecipe` already parses times, nutrition, diets, keywords, rating and video. The draft doesn't use them yet.
- When a page has no recipe, call `RecipeParser.diagnose(html:)` to find the reason.
