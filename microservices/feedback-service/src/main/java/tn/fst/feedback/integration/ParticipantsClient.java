package tn.fst.feedback.integration;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.*;
@FeignClient(name="participant-service")
public interface ParticipantsClient {
 record Participant(Integer idPart,String nom,String prenom,String tache,Boolean active){}
 @GetMapping("/api/v1/participants/{id}") Participant get(@PathVariable("id") int id);
}
