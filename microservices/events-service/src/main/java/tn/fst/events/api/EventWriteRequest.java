package tn.fst.events.api;
import java.time.LocalDate;
import java.math.BigDecimal;
import jakarta.validation.constraints.*;
public record EventWriteRequest(@NotBlank @Size(max=255) String description,
 @NotNull LocalDate dateDebut,@NotNull LocalDate dateFin,
 @NotNull @DecimalMin("0.00") @Digits(integer=12,fraction=2) BigDecimal cout) {}
