package tn.fst.events.clients;
import java.util.List;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.*;
@FeignClient(name="logistics-service")
public interface LogisticsFeignClient {
 record Resource(Integer idLog,String description,Boolean reserve,Float prixUnit,Integer quantite,Boolean archived){}
 @GetMapping("/logistics/{id}") Resource get(@PathVariable("id") int id);
 @GetMapping("/logistics/batch") List<Resource> batch(@RequestParam("ids") List<Integer> ids);
}
