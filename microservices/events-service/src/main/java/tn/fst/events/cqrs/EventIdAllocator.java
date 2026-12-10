package tn.fst.events.cqrs;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import jakarta.annotation.PostConstruct;

/** A shared numeric allocator for legacy and CQRS creates. Existing IDs are untouched. */
@Service
public class EventIdAllocator {
 private final JdbcTemplate jdbc;
 public EventIdAllocator(JdbcTemplate jdbc){this.jdbc=jdbc;}
 @PostConstruct void initialize(){
  jdbc.execute("CREATE TABLE IF NOT EXISTS event_id_allocator (slot INTEGER PRIMARY KEY, next_id BIGINT NOT NULL)");
  try{jdbc.update("INSERT INTO event_id_allocator(slot,next_id) VALUES (1,1)");}
  catch(org.springframework.dao.DuplicateKeyException alreadyInitialized){/* retain allocator */}
 }
 @Transactional(propagation=Propagation.REQUIRES_NEW)
 public int next(){
  Long next=jdbc.queryForObject("SELECT next_id FROM event_id_allocator WHERE slot=1 FOR UPDATE",Long.class);
  Long maximum=jdbc.queryForObject("SELECT COALESCE(MAX(id_event),0) FROM event",Long.class);
  if(next==null||maximum==null||next<1||maximum<0)throw new IllegalStateException("Event allocator state unavailable or invalid");
  if(maximum>=Integer.MAX_VALUE-1L||next>=Integer.MAX_VALUE)throw new IllegalStateException("Event ID capacity exhausted");
  long id=Math.max(next,maximum+1);
  if(id>=Integer.MAX_VALUE)throw new IllegalStateException("Event ID capacity exhausted");
  jdbc.update("UPDATE event_id_allocator SET next_id=? WHERE slot=1",id+1);
  return Math.toIntExact(id);
 }
}
