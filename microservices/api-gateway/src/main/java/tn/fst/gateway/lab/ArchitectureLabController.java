package tn.fst.gateway.lab;

import java.io.IOException;
import java.util.*;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Profile;
import org.springframework.web.bind.annotation.*;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;
import tools.jackson.databind.JsonNode;

@RestController @RequestMapping("/lab") @Profile("architecture-lab")
@ConditionalOnProperty(name="architecture-lab.enabled",havingValue="true")
public class ArchitectureLabController {
 private final ArchitectureLabService lab;
 public ArchitectureLabController(ArchitectureLabService lab){this.lab=lab;}
 public record Execute(String scenario,boolean confirmed){}
 @GetMapping("/status") public Mono<Map<String,Object>> status(){return Mono.fromCallable(lab::snapshot).subscribeOn(Schedulers.boundedElastic());}
 @GetMapping("/runs") public Mono<List<JsonNode>> runs(){return Mono.fromCallable(lab::history).subscribeOn(Schedulers.boundedElastic());}
 @GetMapping("/runs/{id}") public Mono<JsonNode> run(@PathVariable String id){return Mono.fromCallable(()->lab.read(id)).subscribeOn(Schedulers.boundedElastic());}
 @PostMapping("/runs") public Mono<Map<String,String>> execute(@RequestBody Execute request){return Mono.fromCallable(()->lab.start(request.scenario(),request.confirmed())).subscribeOn(Schedulers.boundedElastic());}
 @PostMapping("/runs/{id}/cancel") public Mono<Map<String,String>> cancel(@PathVariable String id){return Mono.fromCallable(()->{lab.cancel(id);return Map.of("status","CANCELLATION_REQUESTED");}).subscribeOn(Schedulers.boundedElastic());}
 @GetMapping("/evidence") public Mono<List<Map<String,Object>>> evidence(){return Mono.fromCallable(lab::evidence).subscribeOn(Schedulers.boundedElastic());}
}
