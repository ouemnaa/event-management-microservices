package tn.fst.events.services;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.events.domain.Registration;
import tn.fst.events.persistence.*;
@Service
@Transactional(readOnly=true)
public class RegistrationStore {
 private final EventRepository events;private final RegistrationRepository registrations;private final LogisticsLinkRepository logistics;
 public RegistrationStore(EventRepository events,RegistrationRepository registrations,LogisticsLinkRepository logistics){this.events=events;this.registrations=registrations;this.logistics=logistics;}
 private void exists(int id){if(!events.existsById(id))throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found");}
 private void lock(int id){events.lock(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found"));}
 public void assertEvent(int id){exists(id);}
 @Transactional public void add(int eventId,int participantId){
  lock(eventId);
  if(registrations.existsByEventIdAndParticipantId(eventId,participantId))throw new ResponseStatusException(HttpStatus.CONFLICT,"Participant already registered");
  registrations.saveAndFlush(new Registration(eventId,participantId));
 }
 public List<Integer> ids(int eventId,int page,int size){
  exists(eventId);if(page<0||size<1||size>100)throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"page must be non-negative; size must be 1-100");
  return registrations.findByEventIdOrderByIdAsc(eventId,org.springframework.data.domain.PageRequest.of(page,size)).stream().map(r->r.participantId).toList();}
 public long count(int eventId){exists(eventId);return registrations.countByEventId(eventId);}
 @Transactional public void remove(int eventId,int participantId){lock(eventId);if(registrations.deleteByEventIdAndParticipantId(eventId,participantId)==0)throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Registration not found");}
 @Transactional public void deleteEvent(int eventId){
  var event=events.lock(eventId).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found"));
  if(event.aggregateId!=null)throw new ResponseStatusException(HttpStatus.CONFLICT,"CQRS Event deletion is deferred to preserve history and dependent workflows");
  if(registrations.countByEventId(eventId)>0||logistics.countByEventId(eventId)>0)throw new ResponseStatusException(HttpStatus.CONFLICT,"Remove registrations and logistics associations before deleting event");events.deleteById(eventId);
 }
}
