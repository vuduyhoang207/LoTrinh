package vn.example.lotrinhauto;
import android.content.*;
import android.net.Uri;
import androidx.car.app.*;
import androidx.car.app.model.*;
import androidx.car.app.validation.HostValidator;
public class AutoService extends CarAppService {
    @Override public HostValidator createHostValidator() {
        return new HostValidator.Builder(this).addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample).build();
    }
    @Override public Session onCreateSession() {
        return new Session() {
            @Override public Screen onCreateScreen(Intent intent) {
                return new Screen(getCarContext()) {
                    @Override public Template onGetTemplate() {
                        SharedPreferences data = getCarContext().getSharedPreferences("places",MODE_PRIVATE);
                        ItemList.Builder items = new ItemList.Builder().setNoItemsMessage("Lưu điểm đến trên điện thoại khi dừng xe");
                        for(int i=0;i<5;i++) {
                            String xy = data.getString("p"+i,null);
                            if(xy==null) continue;
                            items.addItem(new Row.Builder().setTitle(data.getString("n"+i,xy)).addText(xy).setOnClickListener(()->{
                                try { getCarContext().startCarApp(new Intent(CarContext.ACTION_NAVIGATE,Uri.parse("geo:0,0?q="+xy))); }
                                catch (RuntimeException ex) { CarToast.makeText(getCarContext(),"Chưa mở được ứng dụng dẫn đường",CarToast.LENGTH_SHORT).show(); }
                            }).build());
                        }
                        return new ListTemplate.Builder().setHeaderAction(Action.APP_ICON).setTitle("Điểm đến đã lưu").setSingleList(items.build()).build();
                    }
                };
            }
        };
    }
}
