package lk.gunathilakamotors.garagedesk.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

/** Request bodies. Optional fields are null when not sent. */
public final class Requests {

    private Requests() {
    }

    public record Login(
            @NotBlank(message = "Email is required") String email,
            @NotBlank(message = "Password is required") String password) {
    }

    public record Settings(String name, String tagline, String address, String phone, String email, String reg,
            @DecimalMin(value = "0", message = "VAT % must be between 0 and 30")
            @DecimalMax(value = "30", message = "VAT % must be between 0 and 30") BigDecimal taxRate,
            @DecimalMin(value = "0", message = "Labour rate cannot be negative") BigDecimal labourRate) {
    }

    public record Technician(String name, String role, String phone) {
    }

    /** id is optional: a phone working offline sends its own id so later changes can refer to the record. */
    public record Customer(UUID id, String name, String phone, String email, String address) {
    }

    public record Vehicle(UUID id, UUID customerId, String reg, String make, String model, Integer year, String fuel, Integer odo) {
    }

    public record Part(UUID id, String sku, String name, String cat, String unit, BigDecimal price, BigDecimal cost,
            BigDecimal stock, BigDecimal reorder) {
    }

    public record StockAdjust(
            @NotNull(message = "Change is required")
            @DecimalMin(value = "-10000", message = "Change must be between -10000 and 10000")
            @DecimalMax(value = "10000", message = "Change must be between -10000 and 10000") BigDecimal change,
            String reason) {
    }

    public record JobCreate(UUID id, UUID customerId, @Valid Customer newCustomer, UUID vehicleId, @Valid Vehicle newVehicle,
            String type, UUID techId, LocalDate date, String start, BigDecimal hours, Integer odoIn, String complaint) {
    }

    public record StatusChange(@NotBlank(message = "status is required") String status) {
    }

    public record ChecklistToggle(boolean done) {
    }

    public record PartLine(
            UUID id,
            @NotNull(message = "partId is required") UUID partId,
            @NotNull(message = "Quantity is required")
            @DecimalMin(value = "0.01", message = "Quantity must be between 0.01 and 1000")
            @DecimalMax(value = "1000", message = "Quantity must be between 0.01 and 1000") BigDecimal qty,
            @DecimalMin(value = "0", message = "Price cannot be negative") BigDecimal price) {
    }

    public record LabourLine(
            UUID id,
            @NotBlank(message = "Description is required") String desc,
            @NotNull(message = "Hours is required")
            @DecimalMin(value = "0.1", message = "Hours must be between 0.1 and 100")
            @DecimalMax(value = "100", message = "Hours must be between 0.1 and 100") BigDecimal hours,
            @DecimalMin(value = "0", message = "Rate cannot be negative") BigDecimal rate) {
    }

    public record Note(UUID id, @NotBlank(message = "Note is required") @Size(max = 2000, message = "Note is too long") String text) {
    }

    public record Image(UUID id, String dataUrl) {
    }

    public record InvoiceCreate(UUID id, @DecimalMin(value = "0", message = "Discount cannot be negative") BigDecimal discount) {
    }

    public record Payment(@NotBlank(message = "Payment method is required") String method) {
    }

    /* ---------- accounts ---------- */

    public record GarageSetup(
            @NotBlank(message = "Garage name is required") String name,
            String tagline, String address, String phone, String email, String reg,
            @DecimalMin(value = "0", message = "VAT % must be between 0 and 30")
            @DecimalMax(value = "30", message = "VAT % must be between 0 and 30") BigDecimal taxRate,
            @DecimalMin(value = "0", message = "Labour rate cannot be negative") BigDecimal labourRate) {
    }

    /** First-run set-up: the garage profile and the owner's account. Allowed only while no user exists. */
    public record Setup(
            @NotNull(message = "Garage details are required") @Valid GarageSetup garage,
            @NotBlank(message = "Owner name is required") String ownerName,
            @NotBlank(message = "Owner email is required") String email,
            @NotBlank(message = "Password is required") String password) {
    }

    /** New staff account. A technician account also gets a technician profile unless techId links an existing one. */
    public record UserCreate(
            @NotBlank(message = "Name is required") String name,
            @NotBlank(message = "Email is required") String email,
            @NotBlank(message = "Role is required") String role,
            @NotBlank(message = "Password is required") String password,
            String phone, String techRole, UUID techId) {
    }

    public record UserUpdate(String name, String email, String role, Boolean active) {
    }

    public record PasswordReset(@NotBlank(message = "New password is required") String password) {
    }

    public record PasswordChange(
            @NotBlank(message = "Current password is required") String current,
            @NotBlank(message = "New password is required") String password) {
    }

    /* ---------- booking (owner) ---------- */

    public record DayHours(Integer weekday, Boolean open, String opens, String closes) {
    }

    public record BookingSettings(Boolean enabled, Integer bays, Integer slotMinutes, Integer leadHours, Integer daysAhead,
            Integer maxOpenRequests, List<DayHours> hours) {
    }

    public record ClosedDate(@NotNull(message = "Date is required") LocalDate date, String reason) {
    }

    /* ---------- appointments ---------- */

    /** Staff booking for a customer (phone call, walk-in). Confirmed at once. */
    public record AppointmentCreate(UUID id, @NotNull(message = "Customer is required") UUID customerId,
            @NotNull(message = "Vehicle is required") UUID vehicleId, String kind, String serviceType,
            @NotNull(message = "Date is required") LocalDate date, @NotBlank(message = "Time is required") String start,
            Integer minutes, String note) {
    }

    /** Customer's request from the app. Staff confirm it. */
    public record AppointmentRequest(UUID id, @NotNull(message = "Choose a vehicle") UUID vehicleId,
            @NotBlank(message = "Choose service, inspection or repair") String kind, String serviceType,
            @NotNull(message = "Choose a date") LocalDate date, @NotBlank(message = "Choose a time") String start,
            @Size(max = 1000, message = "The note is too long") String note) {
    }

    public record AppointmentConfirm(Integer minutes, String note) {
    }

    public record AppointmentPropose(@NotNull(message = "Date is required") LocalDate date,
            @NotBlank(message = "Time is required") String start, Integer minutes, String note) {
    }

    public record AppointmentNote(String note) {
    }

    public record AppointmentArrived(UUID techId, Integer odoIn) {
    }

    /* ---------- customer accounts ---------- */

    public record CustomerRegister(
            @NotBlank(message = "Name is required") @Size(max = 120, message = "Name is too long") String name,
            @NotBlank(message = "Email is required") String email,
            @NotBlank(message = "Phone number is required") String phone,
            @NotBlank(message = "Password is required") String password) {
    }

    public record CustomerProfile(String name, String phone, String address) {
    }

    /** A phone's Firebase Cloud Messaging token, sent after sign-in and whenever Firebase renews it. */
    public record Device(
            @NotBlank(message = "token is required") @Size(max = 4096, message = "token is too long") String token,
            String platform) {
    }

    public record DeviceRemove(@NotBlank(message = "token is required") String token) {
    }

    public record ForgotPassword(@NotBlank(message = "Email is required") String email) {
    }

    public record ResetPassword(@NotBlank(message = "Email is required") String email,
            @NotBlank(message = "Code is required") String code,
            @NotBlank(message = "New password is required") String password) {
    }

    public record DeleteAccount(@NotBlank(message = "Enter your password to confirm") String password) {
    }

    public record CustomerVehicle(UUID id, String reg, String make, String model, Integer year, String fuel, Integer odo) {
    }
}
