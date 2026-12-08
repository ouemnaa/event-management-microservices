package tn.fst.events.domain;
import jakarta.persistence.*;
@Entity
@Table(name="event_registration",uniqueConstraints=@UniqueConstraint(name="uk_registration_event_participant",columnNames={"event_id","participant_id"}))
public class Registration {
 @Id @GeneratedValue(strategy=GenerationType.IDENTITY) public Long id;
 @Column(name="event_id",nullable=false) public Integer eventId;
 @Column(name="participant_id",nullable=false) public Integer participantId;
 protected Registration(){}
 public Registration(int eventId,int participantId){this.eventId=eventId;this.participantId=participantId;}
}
