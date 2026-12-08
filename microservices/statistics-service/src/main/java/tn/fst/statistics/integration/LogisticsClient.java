package tn.fst.statistics.integration;
import java.util.List;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.*;
@FeignClient(name="logistics-service")
public interface LogisticsClient {
 record Resource(Integer idLog,String description,Boolean reserve,Float prixUnit,Integer quantite,Boolean archived){}
 @GetMapping("/logistics/batch") List<Resource> batch(@RequestParam("ids") List<Integer> ids);
 @GetMapping("/logistics") List<Resource> all();
}
