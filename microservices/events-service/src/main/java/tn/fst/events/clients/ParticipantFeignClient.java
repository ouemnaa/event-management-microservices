package tn.fst.events.clients;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.*;
@FeignClient(name="participant-service")
public interface ParticipantFeignClient {
 @GetMapping("/api/v1/participants/batch") java.util.List<ParticipantResponse> batch(@RequestParam("ids") java.util.List<Integer> ids);
 @GetMapping("/api/v1/participants/{id}") ParticipantResponse get(@PathVariable("id") int id);
}
