package lk.gunathilakamotors.garagedesk.service;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;

/** Parts catalogue and stock levels. Every stock change writes a stock_movements row. */
@Service
public class StockService {

    private final Sql sql;
    private final ReadModel read;

    public StockService(Sql sql, ReadModel read) {
        this.sql = sql;
        this.read = read;
    }

    public List<Map<String, Object>> lowStock() {
        return sql.list("SELECT " + ReadModel.PART_COLS + " FROM parts WHERE active AND stock <= reorder ORDER BY name");
    }

    @Transactional
    public Map<String, Object> create(Requests.Part b, CurrentUser user) {
        BigDecimal stock = orZero(Check.number(b.stock(), "Stock", false, 0, 1_000_000));
        UUID id = sql.insert("""
                INSERT INTO parts (id, sku, name, cat, unit, price, cost, stock, reorder)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :sku, :name, :cat, :unit, :price, :cost, :stock, :reorder) RETURNING id""",
                "id", b.id(),
                "sku", Check.text(b.sku(), "SKU", true, 40).toUpperCase(),
                "name", Check.required(b.name(), "Part name"),
                "cat", blankTo(Check.text(b.cat(), "Category"), "Other"),
                "unit", blankTo(Check.text(b.unit(), "Unit"), "pc"),
                "price", Check.number(b.price(), "Price", true, 0, 100_000_000),
                "cost", orZero(Check.number(b.cost(), "Cost", false, 0, 100_000_000)),
                "stock", stock,
                "reorder", orZero(Check.number(b.reorder(), "Reorder level", false, 0, 1_000_000)));
        if (stock.signum() > 0)
            movement(id, stock, "Opening stock", null, user.name());
        return read.part(id);
    }

    @Transactional
    public Map<String, Object> update(UUID id, Requests.Part b) {
        Map<String, Object> c = Sql.cols();
        String sku = Check.text(b.sku(), "SKU", false, 40);
        PeopleService.putIf(c, "sku", sku == null ? null : sku.toUpperCase());
        PeopleService.putIf(c, "name", Check.text(b.name(), "Name"));
        PeopleService.putIf(c, "cat", Check.text(b.cat(), "Category"));
        PeopleService.putIf(c, "unit", Check.text(b.unit(), "Unit"));
        PeopleService.putIf(c, "price", Check.number(b.price(), "Price", false, 0, 100_000_000));
        PeopleService.putIf(c, "cost", Check.number(b.cost(), "Cost", false, 0, 100_000_000));
        PeopleService.putIf(c, "reorder", Check.number(b.reorder(), "Reorder level", false, 0, 1_000_000));
        Map<String, Object> p = read.part(id);
        if (p == null || Boolean.FALSE.equals(sql.value("SELECT active FROM parts WHERE id = :id", Boolean.class, "id", id)))
            throw ApiException.notFound("Part not found");
        sql.patch("parts", id, c, false);
        return read.part(id);
    }

    @Transactional
    public Map<String, Object> adjust(UUID id, Requests.StockAdjust b, CurrentUser user) {
        BigDecimal change = b.change();
        BigDecimal stock = sql.value("SELECT stock FROM parts WHERE id = :id AND active FOR UPDATE", BigDecimal.class, "id", id);
        if (stock == null) throw ApiException.notFound("Part not found");
        if (stock.add(change).signum() < 0) throw ApiException.conflict("Only " + stock.stripTrailingZeros().toPlainString() + " in stock");
        String reason = Check.text(b.reason(), "Reason");
        if (reason == null || reason.isEmpty()) reason = change.signum() > 0 ? "Stock received" : "Stock correction";
        sql.update("UPDATE parts SET stock = stock + :c WHERE id = :id", "id", id, "c", change);
        movement(id, change, reason, null, user.name());
        return read.part(id);
    }

    public List<Map<String, Object>> movements(UUID id) {
        return sql.list("""
                SELECT m.change, m.reason, m.author, m.created_at AS at, j.no AS "jobNo"
                  FROM stock_movements m LEFT JOIN jobs j ON j.id = m.job_id
                 WHERE m.part_id = :id ORDER BY m.created_at DESC LIMIT 50""", "id", id);
    }

    @Transactional
    public void deactivate(UUID id) {
        sql.update("UPDATE parts SET active = false WHERE id = :id", "id", id);
    }

    void movement(UUID partId, BigDecimal change, String reason, UUID jobId, String author) {
        sql.update("""
                INSERT INTO stock_movements (part_id, change, reason, job_id, author)
                VALUES (:p, :c, :r, CAST(:j AS uuid), :a)""",
                "p", partId, "c", change, "r", reason, "j", jobId, "a", author);
    }

    private static BigDecimal orZero(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }

    private static String blankTo(String v, String fallback) {
        return v == null || v.isEmpty() ? fallback : v;
    }
}
