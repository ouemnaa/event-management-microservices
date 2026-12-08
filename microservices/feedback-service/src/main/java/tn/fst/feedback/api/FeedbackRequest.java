package tn.fst.feedback.api;
import jakarta.validation.constraints.*;
import tools.jackson.databind.JsonNode;
import io.swagger.v3.oas.annotations.media.Schema;
public record FeedbackRequest(@NotNull @Positive Integer eventId,@NotNull @Positive Integer participantId,
 @NotNull @Schema(type="integer",minimum="1",maximum="5") JsonNode note,String commentaire){}
