from base import NS, Scenario, kubectl


class BadImage(Scenario):
    id = "bad_image"
    title = "Non-existent image tag"
    hint = "ImagePullBackOff / ErrImagePull. Check kubectl describe pod -> Events and the image tag in deployment ui."

    def inject(self):
        image = kubectl(
            "get", "deploy", "ui", "-n", NS,
            "-o", "jsonpath={.spec.template.spec.containers[0].image}",
        )
        kubectl(
            "set", "image", "deploy/ui",
            "*=public.ecr.aws/aws-containers/retail-store-sample-ui:9.9.9-nonexistent",
            "-n", NS,
        )
        return {"image": image}

    def revert(self, snapshot):
        kubectl("set", "image", "deploy/ui", f"*={snapshot['image']}", "-n", NS)
