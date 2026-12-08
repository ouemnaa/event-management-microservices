package tn.fst.feedback.domain;
import jakarta.persistence.*;
import java.time.Instant;
@Entity @Table(name="feedback",uniqueConstraints=@UniqueConstraint(name="uk_feedback_event_participant",columnNames={"event_id","participant_id"}))
public class Feedback {
 @Id @GeneratedValue(strategy=GenerationType.IDENTITY) public Long id;
 @Column(name="event_id",nullable=false) public Integer eventId;
 @Column(name="participant_id",nullable=false) public Integer participantId;
 @Column(nullable=false) public Integer note;
 @Lob public String commentaire;
 @Column(nullable=false,updatable=false) public Instant date;
 protected Feedback(){}
 public Feedback(int eventId,int participantId,int note,String commentaire,Instant date){this.eventId=eventId;this.participantId=participantId;this.note=note;this.commentaire=commentaire;this.date=date;}
}
