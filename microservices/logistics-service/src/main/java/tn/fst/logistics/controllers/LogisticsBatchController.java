package tn.fst.logistics.controllers;
import java.util.List;
import org.springframework.web.bind.annotation.*;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.logistics.entities.Logistics;
import tn.fst.logistics.repositories.LogisticsRepository;
@RestController
public class LogisticsBatchController {
 private final LogisticsRepository repository;
 public LogisticsBatchController(LogisticsRepository repository){this.repository=repository;}
 @GetMapping("/logistics/batch") public List<Logistics> batch(@RequestParam("ids") List<Integer> ids){
  if(ids.isEmpty()||ids.size()>100)throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Provide 1-100 resource IDs");
  return repository.findAllById(ids);
 }
}
