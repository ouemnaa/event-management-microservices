package tn.fst.events.cqrs;
import jakarta.persistence.*;
@Entity @Table(name="cqrs_event_identity")
public class EventIdentity {
 @Id public Integer eventId;
 @Column(nullable=false,unique=true,length=36) public String aggregateId;
 protected EventIdentity(){}
 public EventIdentity(int id,String aggregateId){eventId=id;this.aggregateId=aggregateId;}
}
