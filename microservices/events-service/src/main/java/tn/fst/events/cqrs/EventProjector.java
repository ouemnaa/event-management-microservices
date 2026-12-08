package tn.fst.events.cqrs;

import org.axonframework.eventhandling.*;
import org.axonframework.config.ProcessingGroup;
import org.axonframework.queryhandling.QueryHandler;
import org.springframework.stereotype.Component;
import org.springframework.context.annotation.Profile;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.events.domain.Event;
import tn.fst.events.persistence.EventRepository;
import tn.fst.events.api.EventResponse;
import static tn.fst.events.cqrs.EventMessages.*;
import java.util.List;

@Component @Profile("cqrs") @ProcessingGroup("event-read-model")
public class EventProjector {
 private io.micrometer.core.instrument.MeterRegistry meters;
 @org.springframework.beans.factory.annotation.Autowired void metrics(io.micrometer.core.instrument.MeterRegistry meters){this.meters=meters;}
 private void handled(String kind,String outcome){if(meters!=null)meters.counter("events.projection.handled","kind",kind,"outcome",outcome).increment();}
 private final EventRepository events;
 private final EventIdentityRepository identities;
 public EventProjector(EventRepository events,EventIdentityRepository identities){this.events=events;this.identities=identities;}
 @EventHandler @Transactional public void on(EventCreatedEvent e,DomainEventMessage<?> message){
  var existing=events.lock(e.eventId());
  if(existing.isPresent()){
   var row=existing.get();ownership(row,e.aggregateId());
   if(row.projectionSequence>=message.getSequenceNumber()){handled("created","duplicate");return;}
   throw new IllegalStateException("Unexpected creation sequence");
  }
  var identity=identities.findById(e.eventId()).orElseGet(()->identities.save(new EventIdentity(e.eventId(),e.aggregateId())));
  if(!identity.aggregateId.equals(e.aggregateId()))throw new IllegalStateException("Numeric Event identity collision");
  var row=new Event(e.description(),e.dateDebut(),e.dateFin(),e.cout());
  row.idEvent=e.eventId();row.aggregateId=e.aggregateId();row.projectionSequence=message.getSequenceNumber();events.saveAndFlush(row);handled("created","applied");
 }
 @EventHandler @Transactional public void on(EventUpdatedEvent e,DomainEventMessage<?> message){
  var row=events.lock(e.eventId()).orElseThrow(()->new IllegalStateException("Creation must project before update"));
  ownership(row,e.aggregateId());
  if(row.projectionSequence>=message.getSequenceNumber()){handled("updated","duplicate");return;}
  if(row.projectionSequence+1!=message.getSequenceNumber())throw new IllegalStateException("Projection sequence gap");
  row.description=e.description();row.dateDebut=e.dateDebut();row.dateFin=e.dateFin();row.cout=e.cout();row.projectionSequence=message.getSequenceNumber();handled("updated","applied");
 }
 private void ownership(Event row,String aggregate){if(!aggregate.equals(row.aggregateId))throw new IllegalStateException("Cannot overwrite legacy or another aggregate's Event");}
 @QueryHandler @Transactional(readOnly=true) public EventResponse handle(FindEventQuery query){
  return EventResponse.from(events.findById(query.eventId()).filter(e->e.aggregateId!=null).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"CQRS Event not projected or not found")));
 }
 @QueryHandler @Transactional(readOnly=true) public List<EventResponse> handle(ListEventsQuery query){return events.findAllByOrderByDateDebutAscIdEventAsc().stream().filter(e->e.aggregateId!=null).map(EventResponse::from).toList();}
}
