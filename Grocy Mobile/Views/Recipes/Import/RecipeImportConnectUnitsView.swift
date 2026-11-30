//
//  RecipeImportConnectUnitsView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftData
import SwiftUI

/// Connects all units of an imported recipe that can't be converted to their product's stock unit yet, in one go:
/// "1 Esslöffel Butter is the same as 15 Gramm". Then Grocy can check the amounts of these ingredients in stock.
struct RecipeImportConnectUnitsView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \MDProduct.name, order: .forward) var mdProducts: MDProducts
    @Query(sort: \MDQuantityUnit.id, order: .forward) var mdQuantityUnits: MDQuantityUnits

    @State private var connections: [RecipeImportUnitConnection]
    @State private var isProcessing: Bool = false
    @State private var isSuccessful: Bool? = nil
    @State private var errorMessage: String? = nil

    init(connections: [RecipeImportUnitConnection]) {
        _connections = State(initialValue: connections)
    }

    private var includedConnections: [RecipeImportUnitConnection] {
        connections.filter { $0.isIncluded && $0.factor > 0 }
    }

    private func saveConnections() async {
        isProcessing = true
        isSuccessful = nil
        errorMessage = nil
        var failedNames: [String] = []
        do {
            // The IDs are counted up here, as the conversions are only loaded again after all are saved
            var nextID = try grocyVM.findNextID(.quantity_unit_conversions)
            for connection in includedConnections {
                guard let product = mdProducts.first(where: { $0.id == connection.productID }) else { continue }
                let conversion = MDQuantityUnitConversion(
                    id: nextID,
                    fromQuID: connection.quID,
                    toQuID: product.quIDStock,
                    factor: connection.factor,
                    productID: product.id
                )
                do {
                    _ = try await grocyVM.postMDObject(object: .quantity_unit_conversions, content: conversion)
                    GrocyLogger.info("Adding conversion for product \(product.name) was successful.")
                    connections.removeAll { $0.id == connection.id }
                    nextID += 1
                } catch {
                    GrocyLogger.error("Adding conversion for product \(product.name) failed. \(error)")
                    failedNames.append(product.name)
                    errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            failedNames.append(contentsOf: includedConnections.compactMap { connection in mdProducts.first(where: { $0.id == connection.productID })?.name })
        }
        await grocyVM.requestData(objects: [.quantity_unit_conversions])
        isSuccessful = failedNames.isEmpty
        isProcessing = false
    }

    var body: some View {
        Form {
            if isSuccessful == false, let errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }

            ForEach($connections) { $connection in
                if let product = mdProducts.first(where: { $0.id == connection.productID }),
                    let quantityUnit = mdQuantityUnits.first(where: { $0.id == connection.quID })
                {
                    Section {
                        MyToggle(isOn: $connection.isIncluded, description: "Connect", icon: MySymbols.connectUnit)
                        if connection.isIncluded {
                            MyDoubleStepper(
                                amount: $connection.factor,
                                description: "Factor",
                                minAmount: 0.0001,
                                amountStep: 1.0,
                                amountName: mdQuantityUnits.first(where: { $0.id == product.quIDStock })?.getName(amount: connection.factor),
                                systemImage: MySymbols.amount
                            )
                        }
                    } header: {
                        Text("1 \(quantityUnit.name) \(product.name) is the same as")
                    } footer: {
                        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                            ForEach(connection.ingredientLines, id: \.self) { line in
                                Text(line)
                            }
                            if connection.isFactorSuggested {
                                Text("The factor is an estimate. Check it before saving.")
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Connect units")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel, action: { dismiss() })
                    .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(
                    role: .confirm,
                    action: {
                        Task { await saveConnections() }
                    },
                    label: {
                        Label("Save", systemImage: isProcessing ? MySymbols.progress : MySymbols.save)
                            .symbolEffect(.variableColor.iterative, isActive: isProcessing)
                    }
                )
                .disabled(includedConnections.isEmpty || isProcessing)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: isSuccessful) {
            if isSuccessful == true {
                dismiss()
            }
        }
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        RecipeImportConnectUnitsView(
            connections: [
                RecipeImportUnitConnection(productID: 1, quID: 2, factor: 15, isFactorSuggested: true, ingredientLines: ["2 EL Butter"])
            ]
        )
    }
}
