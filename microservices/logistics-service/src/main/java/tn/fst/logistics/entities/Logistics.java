package tn.fst.logistics.entities;

import lombok.*;
import jakarta.persistence.Column;
import com.fasterxml.jackson.annotation.JsonCreator;
import lombok.experimental.FieldDefaults;

import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import java.io.Serializable;

@Getter
@Setter

@NoArgsConstructor
@FieldDefaults(level = AccessLevel.PRIVATE)
@Entity
public class Logistics implements Serializable {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    Integer idLog;
    String description;
    boolean reserve;
    float prixUnit;
    int quantite;
    @Column(nullable = false)
    boolean archived;
    @JsonCreator(mode = JsonCreator.Mode.DISABLED)
    public Logistics(Integer idLog,String description,boolean reserve,float prixUnit,int quantite){
        this.idLog=idLog;this.description=description;this.reserve=reserve;this.prixUnit=prixUnit;this.quantite=quantite;
    }

}
