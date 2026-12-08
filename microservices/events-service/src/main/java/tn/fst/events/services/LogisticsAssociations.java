package tn.fst.events.services;
import java.util.*;
import java.math.BigDecimal;
import org.springframework.stereotype.Service;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import io.github.resilience4j.retry.*;
import io.github.resilience4j.ratelimiter.*;
import io.github.resilience4j.circuitbreaker.*;
import tn.fst.events.clients.LogisticsFeignClient;
import tn.fst.events.clients.LogisticsFeignClient.Resource;
@Service
public class LogisticsAssociations {
 private final LogisticsStore store;private final EventService events;private final LogisticsFeignClient client;
 private final Retry retry;private final RateLimiter limit;private final CircuitBreaker breaker;
 public LogisticsAssociations(LogisticsStore store,EventService events,LogisticsFeignClient client,RetryRegistry retries,RateLimiterRegistry limits,CircuitBreakerRegistry breakers){this.store=store;this.events=events;this.client=client;retry=retries.retry("logisticsService");limit=limits.rateLimiter("logisticsService");breaker=breakers.circuitBreaker("logisticsService");}
 private <T>T call(java.util.function.Supplier<T> action){return RateLimiter.decorateSupplier(limit,CircuitBreaker.decorateSupplier(breaker,Retry.decorateSupplier(retry,action))).get();}
 private Resource valid(Resource value){if(value==null||value.idLog()==null||value.reserve()==null||value.archived()==null||value.prixUnit()==null||!Float.isFinite(value.prixUnit())||value.prixUnit()<0||value.quantite()==null||value.quantite()<0)throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Invalid logistics response");return value;}
 public void add(int id,int resource){events.get(id);call(()->{var value=valid(client.get(resource));if(value.idLog()!=resource||value.archived())throw new ResponseStatusException(HttpStatus.CONFLICT,"Resource unavailable for assignment");return value;});store.add(id,resource);}
 public List<Resource> list(int id){return fetch(store.ids(id));}
 private List<Resource> fetch(List<Integer> ids){
  List<Resource> result=new ArrayList<>();for(int start=0;start<ids.size();start+=100){var chunk=ids.subList(start,Math.min(start+100,ids.size()));result.addAll(call(()->{var values=client.batch(chunk);if(values==null||values.size()!=chunk.size())throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Incomplete logistics response");var map=new HashMap<Integer,Resource>();for(var value:values){valid(value);if(!chunk.contains(value.idLog())||map.put(value.idLog(),value)!=null)throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Invalid logistics identities");}return chunk.stream().map(map::get).toList();}));}return result;
 }
 public List<Resource> reserved(int id){return list(id).stream().filter(x->x.reserve()&&!x.archived()).toList();}
 public BigDecimal cost(int id){return reserved(id).stream().map(x->new BigDecimal(x.prixUnit().toString()).multiply(BigDecimal.valueOf(x.quantite()))).reduce(BigDecimal.ZERO,BigDecimal::add);}
 public List<Resource> between(java.time.LocalDate from,java.time.LocalDate to){var selected=events.list(from,to);var ids=selected.stream().flatMap(e->store.ids(e.idEvent()).stream()).distinct().toList();return fetch(ids).stream().filter(x->x.reserve()&&!x.archived()).toList();}
}
