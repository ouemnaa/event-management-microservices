package tn.fst.events.cqrs;

import java.net.URI;
import java.util.*;
import java.util.concurrent.*;
import jakarta.validation.Valid;
import org.axonframework.config.Configuration;
import org.axonframework.axonserver.connector.AxonServerConnectionManager;
import org.axonframework.messaging.responsetypes.ResponseTypes;
import org.springframework.context.annotation.Profile;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.events.api.*;
import static tn.fst.events.cqrs.EventMessages.*;

@RestController @Profile("cqrs") @RequestMapping("/api/v1/events/cqrs")
public class CqrsController {
 private final Configuration axon;private final AxonServerConnectionManager connections;
 private final EventIdentityRepository identities;private final EventIdAllocator ids;
 public CqrsController(Configuration axon,AxonServerConnectionManager connections,EventIdentityRepository identities,EventIdAllocator ids){this.axon=axon;this.connections=connections;this.identities=identities;this.ids=ids;}
 public record Accepted(int idEvent,String aggregateId,String status,String queryUrl){}
 public record HistoryEntry(String eventIdentifier,long sequence,String timestamp,String type,@io.swagger.v3.oas.annotations.media.Schema(oneOf={EventCreatedEvent.class,EventUpdatedEvent.class}) Object payload){}
 @GetMapping("/status") public Map<String,Object> status(){
  var processor=axon.eventProcessingConfiguration().eventProcessor("event-read-model",org.axonframework.eventhandling.TrackingEventProcessor.class).orElseThrow();
  return Map.of("axonConnected",connections.isConnected(connections.getDefaultContext()),"projectionRunning",processor.isRunning(),"projectionError",processor.isError());
 }
 private void available(){if(!connections.isConnected(connections.getDefaultContext()))throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,"Axon Server unavailable; command/history not attempted");}
 private EventIdentity identity(int id){return identities.findById(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"CQRS identity not found; legacy records are not migrated"));}
 @io.swagger.v3.oas.annotations.responses.ApiResponse(responseCode="202",description="COMMITTED_PROJECTION_PENDING",content=@io.swagger.v3.oas.annotations.media.Content(schema=@io.swagger.v3.oas.annotations.media.Schema(implementation=Accepted.class)))
 @PostMapping("/commands") public ResponseEntity<Accepted> create(@Valid @RequestBody EventWriteRequest r){
  EventAggregate.validate(r.description(),r.dateDebut(),r.dateFin(),r.cout());available();
  int id=ids.next();String aggregate=UUID.randomUUID().toString();
  identities.saveAndFlush(new EventIdentity(id,aggregate));
  send(new CreateEventCommand(aggregate,id,r.description(),r.dateDebut(),r.dateFin(),r.cout()));
  return accepted(id,aggregate);
 }
 @io.swagger.v3.oas.annotations.responses.ApiResponse(responseCode="202",description="COMMITTED_PROJECTION_PENDING",content=@io.swagger.v3.oas.annotations.media.Content(schema=@io.swagger.v3.oas.annotations.media.Schema(implementation=Accepted.class)))
 @PutMapping("/commands/{id}") public ResponseEntity<Accepted> update(@PathVariable("id") int id,@Valid @RequestBody EventWriteRequest r){
  EventAggregate.validate(r.description(),r.dateDebut(),r.dateFin(),r.cout());available();var identity=identity(id);
  send(new UpdateEventCommand(identity.aggregateId,r.description(),r.dateDebut(),r.dateFin(),r.cout()));return accepted(id,identity.aggregateId);
 }
 private ResponseEntity<Accepted> accepted(int id,String aggregate){String url="/api/v1/events/cqrs/queries/"+id;return ResponseEntity.accepted().location(URI.create(url)).body(new Accepted(id,aggregate,"COMMITTED_PROJECTION_PENDING",url));}
 private void send(Object command){
  try{axon.commandGateway().sendAndWait(command);}
  catch(RuntimeException e){throw failure(e,"Command failed or outcome uncertain; inspect history before retrying a write");}
 }
 @GetMapping("/queries") public List<EventResponse> list(){return await(axon.queryGateway().query(new ListEventsQuery(),ResponseTypes.multipleInstancesOf(EventResponse.class)));}
 @io.swagger.v3.oas.annotations.responses.ApiResponse(responseCode="200",description="Projected Event",content=@io.swagger.v3.oas.annotations.media.Content(schema=@io.swagger.v3.oas.annotations.media.Schema(implementation=EventResponse.class)))
 @GetMapping("/queries/{id}") public ResponseEntity<?> get(@PathVariable("id") int id){
  identity(id);
  try{return ResponseEntity.ok(await(axon.queryGateway().query(new FindEventQuery(id),ResponseTypes.instanceOf(EventResponse.class))));}
  catch(ResponseStatusException e){if(e.getStatusCode().value()==404)return ResponseEntity.accepted().header("Retry-After","1").body(Map.of("idEvent",id,"status","NOT_PROJECTED","message","Projection pending, failed command or processing error; inspect history and /cqrs/status"));throw e;}
 }
 @GetMapping("/queries/{id}/history") public List<HistoryEntry> history(@PathVariable("id") int id){
  available();var identity=identity(id);
  try{return axon.eventStore().readEvents(identity.aggregateId).asStream().limit(1000).map(e->new HistoryEntry(e.getIdentifier(),e.getSequenceNumber(),e.getTimestamp().toString(),e.getPayloadType().getSimpleName(),e.getPayload())).toList();}
  catch(RuntimeException e){throw failure(e,"Axon event history unavailable");}
 }
 private <T>T await(CompletableFuture<T> future){try{return future.get(5,TimeUnit.SECONDS);}catch(InterruptedException e){Thread.currentThread().interrupt();throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,"Query interrupted");}catch(ExecutionException|TimeoutException e){throw failure(e,"Query unavailable or delayed");}}
 private ResponseStatusException failure(Throwable e,String message){
  for(Throwable cause=e;cause!=null;cause=cause.getCause()){
   if(cause instanceof ResponseStatusException r)return r;
   if(cause instanceof IllegalArgumentException)return new ResponseStatusException(HttpStatus.BAD_REQUEST,"Invalid Event metadata");
   if(cause instanceof org.axonframework.modelling.command.AggregateNotFoundException)return new ResponseStatusException(HttpStatus.NOT_FOUND,"Aggregate not found in event store");
  }
  return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,message);
 }
 @ExceptionHandler(IllegalArgumentException.class) public ResponseEntity<?> invalid(IllegalArgumentException e){return ResponseEntity.badRequest().body(Map.of("code","INVALID_EVENT_METADATA","message",e.getMessage()));}
}
