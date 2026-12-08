package tn.fst.statistics.integration;
import java.util.List;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.*;
@FeignClient(name="participant-service")
public interface ParticipantsClient {
 record Participant(Integer idPart,String nom,String prenom,String tache,Boolean active){}
 @GetMapping("/api/v1/participants/batch") List<Participant> batch(@RequestParam("ids") List<Integer> ids);
 @GetMapping("/api/v1/participants") List<Participant> all();
}
