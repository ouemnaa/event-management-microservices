package tn.fst.participants.api;
import jakarta.validation.constraints.*;
import tn.fst.participants.domain.Tache;
public record ParticipantWriteRequest(@NotBlank @Size(max=255) String nom,
 @NotBlank @Size(max=255) String prenom,@NotNull Tache tache) {}
