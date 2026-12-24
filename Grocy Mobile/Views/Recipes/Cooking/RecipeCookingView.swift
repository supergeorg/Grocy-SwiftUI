//
//  RecipeCookingView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 18.11.26.
//

import SwiftData
import SwiftUI

/// Cooking mode for a recipe: a mise en place checklist of the ingredients first, then one page per preparation step,
/// and a last page to finish (and consume the ingredients).
///
/// The pages scroll horizontally and snap. The steps come from the preparation HTML (`RecipePreparationFormat`):
/// each `<li>` of an `<ol>` is a step; other HTML is split into its paragraphs.
///
/// The cooking mode can be used without touching the screen: by Siri ("Next step in Grocy Mobile", `CookingIntents.swift`)
/// and by its own voice control (`CookingVoiceControl`), which listens for short commands while it's turned on. Both act
/// on the `CookingSession`, which holds the page.
struct RecipeCookingView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    /// Whether the voice control was on the last time; it starts again with the next cooking mode.
    @AppStorage("cookingVoiceControl") private var voiceControlEnabled: Bool = false
    @AppStorage("localizationKey") private var localizationKey: String = "en"

    @Query private var mdProducts: MDProducts
    @Query private var mdQuantityUnits: MDQuantityUnits
    @Query private var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query private var ingredients: [RecipePosResolvedElement]

    let recipe: Recipe

    /// The ingredients the person has ready, by `RecipePosResolvedElement.miseEnPlaceID`. Owned by the recipe screen,
    /// so its ingredient checkboxes (Grocy's "recipes_show_ingredient_checkbox") show the same state.
    @Binding var readyIngredients: Set<String>
    /// The page and what Siri and the voice control need to know about the recipe.
    @State private var session: CookingSession
    @State private var voiceControl = CookingVoiceControl()

    @State private var showConsumeConfirmation: Bool = false
    @State private var isProcessing: Bool = false
    @State private var isConsumed: Bool = false
    @State private var errorMessage: String?
    #if os(macOS)
        /// Keeps the display awake while the cooking window is open.
        @State private var displaySleepActivity: (any NSObjectProtocol)?
    #elseif os(iOS)
        /// The cooking mode on the Lock Screen and in the Dynamic Island while it's open.
        @State private var liveActivity = CookingLiveActivityController()
    #endif

    init(recipe: Recipe, readyIngredients: Binding<Set<String>>) {
        self.recipe = recipe
        _readyIngredients = readyIngredients
        _session = State(initialValue: CookingSession(recipeID: recipe.id, recipeName: recipe.name))
        let recipeID = recipe.id
        _ingredients = Query(filter: #Predicate<RecipePosResolvedElement> { $0.recipeID == recipeID })
    }

    // MARK: Data

    private var steps: [RecipePreparationStep] {
        RecipePreparationFormat.steps(fromHTML: recipe.recipeDescription)
    }

    private var ingredientGroups: [(name: String, ingredients: [CookingIngredient])] {
        ingredients.groupedForDisplay.map { group in
            (name: group.name, ingredients: group.ingredients.map(cookingIngredient))
        }
    }

    private func cookingIngredient(_ ingredient: RecipePosResolvedElement) -> CookingIngredient {
        let display = RecipeAmountConversion.displayAmount(
            for: ingredient,
            products: mdProducts,
            quantityUnits: mdQuantityUnits,
            conversions: mdQuantityUnitConversions
        )
        let amountText: String
        if !ingredient.recipeVariableAmount.isEmpty {
            amountText = ingredient.recipeVariableAmount
        } else {
            let unitName = display.unit?.getName(amount: display.amount) ?? ""
            amountText = unitName.isEmpty ? display.amount.formattedAmount : "\(display.amount.formattedAmount) \(unitName)"
        }
        return CookingIngredient(
            id: ingredient.miseEnPlaceID,
            name: ingredient.productName,
            amountText: amountText,
            note: ingredient.note
        )
    }

    // MARK: Pages

    /// Page 0 is the mise en place, then one page per step, then the finish page.
    private var pageCount: Int { steps.count + 2 }
    private var finishPage: Int { pageCount - 1 }
    private var page: Int { session.page }

    private func goToPage(_ newPage: Int) {
        session.goTo(page: newPage)
    }

    // MARK: Voice

    /// Hands Siri and the voice control the current steps and ingredients.
    private func updateSession() {
        session.recipeName = recipe.name
        session.steps = steps
        session.ingredients = ingredientGroups.flatMap(\.ingredients)
        session.reduceMotion = reduceMotion
    }

    private func toggleVoiceControl() {
        if voiceControl.isOn {
            voiceControl.stop()
            voiceControlEnabled = false
        } else {
            voiceControlEnabled = true
            Task { await voiceControl.start(session: session, localizationKey: localizationKey) }
        }
    }

    private var pageTitle: LocalizedStringKey {
        if page == 0 { return "Mise en place" }
        if page == finishPage { return "Finished" }
        return "Step \(page) of \(steps.count)"
    }

    private var nextButtonTitle: LocalizedStringKey {
        if page == 0 { return steps.isEmpty ? "Finish" : "Start cooking" }
        return page == finishPage - 1 ? "Finish" : "Next"
    }

    // MARK: Actions

    private func consumeIngredients() async {
        isProcessing = true
        do {
            try await grocyVM.consumeRecipe(recipeID: recipe.id)
            GrocyLogger.info("Consume all ingredients of recipe \(recipe.name) successful.")
            await grocyVM.requestData(objects: [.recipes_pos_resolved], additionalObjects: [.stock, .volatileStock, .recipeFulfillments])
            errorMessage = nil
            isConsumed = true
        } catch {
            GrocyLogger.error("Consume all ingredients of recipe \(recipe.name) failed. \(error)")
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
        }
        isProcessing = false
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            pager
                // Above the bottom bar on every page, so a timer is in view whatever the step.
                .safeAreaBar(edge: .bottom) {
                    VStack(spacing: 0) {
                        CookingVoiceStatusView(voiceControl: voiceControl)
                        CookingTimersBar(recipeID: recipe.id) { timer in
                            if let stepNumber = timer.stepNumber, timer.recipeID == recipe.id {
                                goToPage(stepNumber)
                            }
                        }
                    }
                }
                .navigationTitle(recipe.name)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #else
                    // The window's title is the recipe, the subtitle where in it the cook is.
                    .navigationSubtitle(Text(pageTitle))
                #endif
                .toolbar {
                    #if os(iOS)
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) {
                                dismiss()
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                        ToolbarItem(placement: .primaryAction) {
                            voiceControlButton
                        }
                        ToolbarItem(placement: .bottomBar) {
                            previousButton
                        }
                        ToolbarSpacer(.flexible, placement: .bottomBar)
                        ToolbarItem(placement: .bottomBar) {
                            pageIndicator
                        }
                        // Plain text, not a control, so no glass behind it.
                        .sharedBackgroundVisibility(.hidden)
                        ToolbarSpacer(.flexible, placement: .bottomBar)
                        ToolbarItem(placement: .bottomBar) {
                            nextButton
                        }
                    #else
                        // A window of its own on the Mac (closed with its close button): going back at the leading edge
                        // like a browser's back button, the next step as the window's prominent action.
                        ToolbarItem(placement: .navigation) {
                            previousButton
                        }
                        ToolbarItem(placement: .primaryAction) {
                            voiceControlButton
                        }
                        ToolbarItem(placement: .primaryAction) {
                            nextButton
                        }
                    #endif
                }
        }
        #if os(macOS)
            .frame(minWidth: Constants.macOSCookingMinWidth, minHeight: Constants.macOSCookingMinHeight)
            // The display stays on while cooking, so the step is still visible with dough on the fingers.
            .onAppear { displaySleepActivity = ProcessInfo.processInfo.beginActivity(options: .idleDisplaySleepDisabled, reason: "Cooking") }
            .onDisappear {
                if let displaySleepActivity { ProcessInfo.processInfo.endActivity(displaySleepActivity) }
                displaySleepActivity = nil
            }
        #else
            // The screen stays on while cooking, so the step is still visible with dough on the fingers.
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        #endif
        .onAppear {
            updateSession()
            session.activate()
            #if os(iOS)
                liveActivity.start(session: session)
            #endif
            if voiceControlEnabled {
                Task { await voiceControl.start(session: session, localizationKey: localizationKey) }
            }
        }
        .onDisappear {
            voiceControl.stop()
            session.deactivate()
            #if os(iOS)
                liveActivity.end()
            #endif
        }
        // On the Mac, Siri acts on the cooking window in front.
        .onChange(of: appearsActive) { _, isActive in
            if isActive { session.activate() }
        }
        .onChange(of: steps) { updateSession() }
        .onChange(of: ingredientGroups.flatMap(\.ingredients)) { updateSession() }
        .onChange(of: reduceMotion) { updateSession() }
        .sensoryFeedback(.selection, trigger: session.page)
        .sensoryFeedback(.success, trigger: isConsumed) { _, newValue in newValue }
        .alert(
            "Consume all ingredients needed by this recipe",
            isPresented: $showConsumeConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                Button("Consume") {
                    Task { await consumeIngredients() }
                }
            },
            message: {
                Text(
                    "\(Text("Are you sure you want to consume all ingredients needed by recipe \"\(recipe.name)\" (ingredients marked with \"only check if any amount is in stock\" will be ignored)?"))\n\n\(Text("For ingredients that are only partially in stock, the in stock amount will be consumed."))"
                )
            }
        )
    }

    /// The pages, swiped horizontally. iOS uses the system's paging tab view (it handles the lists' safe areas);
    /// macOS has no page style, so it uses a paging scroll view.
    @ViewBuilder
    private var pager: some View {
        #if os(iOS)
            TabView(selection: $session.page) {
                ForEach(0..<pageCount, id: \.self) { index in
                    pageContent(index)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color(.systemGroupedBackground))
        #else
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        pageContent(index)
                            .containerRelativeFrame([.horizontal, .vertical])
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(
                id: Binding {
                    Optional(session.page)
                } set: {
                    if let newPage = $0 { session.page = newPage }
                }
            )
            .scrollIndicators(.hidden)
        #endif
    }

    @ViewBuilder
    private func pageContent(_ index: Int) -> some View {
        if index == 0 {
            miseEnPlacePage
        } else if index == finishPage {
            finishPageContent
        } else if steps.indices.contains(index - 1) {
            CookingStepPageView(
                step: steps[index - 1],
                number: index,
                count: steps.count,
                ingredients: CookingSession.ingredients(ingredientGroups.flatMap(\.ingredients), mentionedIn: steps[index - 1]),
                onStartTimer: { duration in
                    Task {
                        await CookingTimerStore.shared.start(
                            duration: duration.seconds,
                            recipeID: recipe.id,
                            recipeName: recipe.name,
                            stepNumber: index
                        )
                    }
                }
            )
        }
    }

    // MARK: Navigation bar

    private var previousButton: some View {
        Button {
            goToPage(page - 1)
        } label: {
            Label("Back", systemImage: MySymbols.previousStep)
                .macHelp("Back")
        }
        .disabled(page == 0)
        .keyboardShortcut(.leftArrow, modifiers: [])
    }

    @ViewBuilder
    private var nextButton: some View {
        if page == finishPage {
            Button("Done") {
                dismiss()
            }
            .buttonStyle(.glassProminent)
            .keyboardShortcut(.defaultAction)
        } else {
            Button {
                goToPage(page + 1)
            } label: {
                // Text and symbol: the title says what comes next ("Start cooking", "Finish").
                // Not a Label: the toolbar would show only its icon.
                HStack(spacing: Spacing.xSmall) {
                    Text(nextButtonTitle)
                    Image(systemName: MySymbols.nextStep)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.glassProminent)
            .keyboardShortcut(.rightArrow, modifiers: [])
        }
    }

    private var voiceControlButton: some View {
        let title: LocalizedStringKey = voiceControl.isOn ? "Turn off voice control" : "Turn on voice control"
        return Button {
            toggleVoiceControl()
        } label: {
            Label(title, systemImage: voiceControl.isOn ? MySymbols.voiceControlOn : MySymbols.voiceControl)
                .macHelp(title)
        }
        .symbolEffect(.variableColor.iterative, isActive: voiceControl.state == .listening)
    }

    private var pageIndicator: some View {
        Text(pageTitle)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : .default, value: page)
    }
}

// MARK: - Mise en place

extension RecipeCookingView {
    private var allIngredientIDs: [String] {
        ingredientGroups.flatMap { $0.ingredients.map(\.id) }
    }

    private var readyCount: Int {
        allIngredientIDs.filter { readyIngredients.contains($0) }.count
    }

    private func readyBinding(_ id: String) -> Binding<Bool> {
        Binding {
            readyIngredients.contains(id)
        } set: { isReady in
            if isReady {
                readyIngredients.insert(id)
            } else {
                readyIngredients.remove(id)
            }
        }
    }

    private var miseEnPlacePage: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Label("Mise en place", systemImage: MySymbols.miseEnPlace)
                        .font(.title2.bold())
                    Text("Get all ingredients ready before you start cooking.")
                        .foregroundStyle(.secondary)
                    if recipe.desiredServings > 0 {
                        Label("Servings: \(recipe.desiredServings.formattedAmount)", systemImage: MySymbols.servings)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !allIngredientIDs.isEmpty {
                        ProgressView(value: Double(readyCount), total: Double(allIngredientIDs.count)) {
                            Text("\(readyCount) of \(allIngredientIDs.count) ready")
                                .font(.subheadline)
                                .monospacedDigit()
                        }
                        .tint(Color(.GrocyColors.grocyGreen))
                        .padding(.top, Spacing.xxSmall)
                    }
                }
                .padding(.vertical, Spacing.xxSmall)
            }

            if ingredients.isEmpty {
                ContentUnavailableView("No ingredients", systemImage: MySymbols.miseEnPlace)
                    .listRowBackground(Color.clear)
            }

            ForEach(ingredientGroups, id: \.name) { group in
                Section {
                    ForEach(group.ingredients) { ingredient in
                        Toggle(isOn: readyBinding(ingredient.id)) {
                            MiseEnPlaceIngredientLabel(ingredient: ingredient, isReady: readyIngredients.contains(ingredient.id))
                        }
                        #if os(macOS)
                            .toggleStyle(.checkbox)
                        #else
                            .toggleStyle(.miseEnPlace)
                        #endif
                    }
                } header: {
                    if group.name.isEmpty {
                        Text("Ingredients")
                    } else {
                        Text(group.name)
                    }
                }
            }
        }
        #if os(macOS)
            .listStyle(.inset)
        #else
            .listStyle(.insetGrouped)
        #endif
        .frame(maxWidth: Sizes.cookingReadableWidth)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: readyIngredients)
    }

    // MARK: Finish

    private var finishPageContent: some View {
        ScrollView(.vertical) {
            VStack(spacing: Spacing.large) {
                Image(systemName: MySymbols.cookingFinished)
                    .font(.system(.largeTitle))
                    .imageScale(.large)
                    .foregroundStyle(.tint)
                    .symbolEffect(.bounce, value: isConsumed)
                    .accessibilityHidden(true)

                Text("Enjoy your meal!")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)

                if let errorMessage {
                    Label(errorMessage, systemImage: MySymbols.error)
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                }

                if isConsumed {
                    Label("The ingredients were consumed from your stock.", systemImage: MySymbols.success)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if !ingredients.isEmpty {
                    Text("Consume the ingredients to take them out of your stock.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        showConsumeConfirmation = true
                    } label: {
                        Label("Consume all ingredients needed by this recipe", systemImage: MySymbols.consume)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isProcessing)
                    if isProcessing {
                        ProgressView()
                    }
                }
            }
            .padding()
            .frame(maxWidth: Sizes.cookingReadableWidth)
            // The page's width, so the content is centered (a vertical scroll view doesn't stretch it).
            .containerRelativeFrame(.horizontal)
        }
        .defaultScrollAnchor(.center)
    }
}

// MARK: - Supporting types

/// An ingredient as cooking mode shows it.
struct CookingIngredient: Identifiable, Hashable {
    /// Recipe, position and product, so it stays the same across syncs.
    var id: String
    var name: String
    var amountText: String
    var note: String

    static let mentionOptions: String.CompareOptions = [.regularExpression, .caseInsensitive, .diacriticInsensitive]

    /// Finds the name at the start of a word, with a short ending of the word ("eggs" for "egg", "Eier" for "Ei"),
    /// but only the name in a longer word ("Zucker" in "Zuckerrübensirup").
    var mentionPattern: String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: name) + "(?:\\p{L}{0,3}(?![\\p{L}\\p{N}]))?"
    }
}

private struct MiseEnPlaceIngredientLabel: View {
    var ingredient: CookingIngredient
    var isReady: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            Text("\(Text(ingredient.amountText).fontWeight(.semibold)) \(ingredient.name)")
                .strikethrough(isReady)
            if !ingredient.note.isEmpty {
                Text(ingredient.note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(isReady ? .secondary : .primary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(iOS)
    /// A checklist row like in Reminders: a circle that fills with a checkmark. The whole row toggles.
    /// macOS uses the system checkbox instead.
    struct MiseEnPlaceToggleStyle: ToggleStyle {
        func makeBody(configuration: Configuration) -> some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: Spacing.medium) {
                    Image(systemName: configuration.isOn ? MySymbols.ingredientReady : MySymbols.ingredientNotReady)
                        .font(.title2)
                        .foregroundStyle(configuration.isOn ? Color(.GrocyColors.grocyGreen) : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    configuration.label
                }
                .frame(minHeight: Sizes.minimumHitTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // A button for the layout, a toggle for VoiceOver: it says whether the ingredient is ready.
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) {
                    configuration.label
                }
            }
        }
    }

    extension ToggleStyle where Self == MiseEnPlaceToggleStyle {
        static var miseEnPlace: MiseEnPlaceToggleStyle { MiseEnPlaceToggleStyle() }
    }
#endif

// MARK: - Preview

#Preview("Recipe with steps", traits: .previewData) {
    @Previewable @Query(filter: #Predicate<Recipe> { $0.id == 1 }) var recipes: Recipes
    @Previewable @State var readyIngredients: Set<String> = []
    if let recipe = recipes.first {
        RecipeCookingView(recipe: recipe, readyIngredients: $readyIngredients)
            .onAppear {
                recipe.recipeDescription = RecipePreparationFormat.html(
                    introduction: "A quick weeknight dinner.",
                    steps: [
                        RecipePreparationStep(section: "Sauce", title: "Onions", text: "Finely chop the onions and fry them in a little oil until golden."),
                        RecipePreparationStep(
                            section: "Sauce",
                            title: nil,
                            text: "Add the tomatoes, season with salt and pepper and let it simmer for 15 minutes."
                        ),
                        RecipePreparationStep(
                            section: "Pasta",
                            title: "Cook the pasta",
                            text: "Cook the pasta in plenty of salted water until al dente.\nDrain and mix it with the sauce."
                        ),
                    ]
                )
            }
    }
}

#Preview("Without preparation", traits: .previewData) {
    @Previewable @State var readyIngredients: Set<String> = []
    RecipeCookingView(recipe: Recipe(name: "Recipe without steps"), readyIngredients: $readyIngredients)
}
