//
//  StockProductDetailsModelTests.swift
//  Grocy MobileTests
//
//  Created by Georg Meißner on 29.11.26.
//

import Foundation
import Testing

@testable import Grocy_Mobile

@MainActor
@Suite("Stock product details model")
struct StockProductDetailsModelTests {
    /// The details of a product that isn't in stock, as Grocy 4.7.1 returns them from /stock/products/{id}: no due date
    /// and, here, no location.
    private static let notInStockJSON = """
        {"product":{"id":5,"name":"Not in stock","description":null,"product_group_id":null,"active":1,"location_id":3,
        "shopping_location_id":null,"qu_id_purchase":2,"qu_id_stock":2,"min_stock_amount":0,"default_best_before_days":0,
        "default_best_before_days_after_open":0,"default_best_before_days_after_freezing":0,"default_best_before_days_after_thawing":0,
        "picture_file_name":null,"enable_tare_weight_handling":0,"tare_weight":0,"not_check_stock_fulfillment_for_recipes":0,
        "parent_product_id":null,"calories":null,"cumulate_min_stock_amount_of_sub_products":0,"due_type":1,"quick_consume_amount":1,
        "hide_on_stock_overview":0,"default_stock_label_type":0,"should_not_be_frozen":0,"treat_opened_as_out_of_stock":1,"no_own_stock":0,
        "default_consume_location_id":null,"move_on_open":0,"row_created_timestamp":"2026-11-29 22:32:31","qu_id_consume":2,
        "auto_reprint_stock_label":0,"quick_open_amount":1,"qu_id_price":2,"disable_open":0,"default_purchase_price_type":1},
        "product_barcodes":[],"last_purchased":null,"last_used":null,"stock_amount":0,"stock_value":0,"stock_amount_opened":0,
        "stock_amount_aggregated":0,"stock_amount_opened_aggregated":0,"quantity_unit_stock":{"id":2,"name":"Piece","description":null,
        "row_created_timestamp":"2026-11-29 22:32:31","name_plural":null,"plural_forms":null,"active":1},
        "default_quantity_unit_purchase":{"id":2,"name":"Piece","description":null,"row_created_timestamp":"2026-11-29 22:32:31",
        "name_plural":null,"plural_forms":null,"active":1},"default_quantity_unit_consume":{"id":2,"name":"Piece","description":null,
        "row_created_timestamp":"2026-11-29 22:32:31","name_plural":null,"plural_forms":null,"active":1},"quantity_unit_price":{"id":2,
        "name":"Piece","description":null,"row_created_timestamp":"2026-11-29 22:32:31","name_plural":null,"plural_forms":null,"active":1},
        "last_price":null,"avg_price":null,"oldest_price":null,"current_price":null,"last_shopping_location_id":null,
        "default_shopping_location_id":null,"next_due_date":null,"location":null,"average_shelf_life_days":-1,"spoil_rate_percent":0,
        "is_aggregated_amount":0,"has_childs":false,"default_consume_location":null,"qu_conversion_factor_purchase_to_stock":1,
        "qu_conversion_factor_price_to_stock":1}
        """

    @Test("The details of a product that isn't in stock are decoded")
    func notInStock() throws {
        let details = try JSONDecoder().decode(StockProductDetails.self, from: Data(Self.notInStockJSON.utf8))
        #expect(details.productID == 5)
        #expect(details.stockAmount == 0)
        #expect(details.nextDueDate.isEmpty)
        // Without a location in the answer, the product's default location.
        #expect(details.locationID == 3)
    }
}
