fn test_stock_collects_invalid_fields_and_keys_include_tenant() {
    guard let _s = new_stock("", "bad:sku", -1) else |e| {
        assert(strings.contains(e, "tenant_id") && strings.contains(e, "sku") && strings.contains(e, "available"));
        assert((key("tenant_a", "sku") ?? "") != (key("tenant_b", "sku") ?? ""));
        return;
    }
    panic("invalid stock accepted");
}
