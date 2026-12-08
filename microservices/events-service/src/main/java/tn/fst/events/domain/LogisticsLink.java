package tn.fst.events.domain;
import jakarta.persistence.*;
@Entity
@Table(name="event_logistics_link",uniqueConstraints=@UniqueConstraint(name="uk_logistics_single_event",columnNames="logistics_id"))
public class LogisticsLink {
 @Id @GeneratedValue(strategy=GenerationType.IDENTITY) public Long id;
 @Column(name="event_id",nullable=false) public Integer eventId;
 @Column(name="logistics_id",nullable=false) public Integer logisticsId;
 protected LogisticsLink(){}
 public LogisticsLink(int eventId,int logisticsId){this.eventId=eventId;this.logisticsId=logisticsId;}
}
